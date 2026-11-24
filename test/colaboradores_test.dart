import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/colaboradores.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

import 'apoyo.dart';

// «Colaboradores» de Mi panel (app 0.9.15, 3 nov 2026), contra lo que devuelven `ColaboradoresPanelController::lista`,
// `ficha` y `resumen`, y `ColaboradoresController::documentoSubir` por las rutas del token (`ChatAppColaboradoresTest`
// en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// `EnMiPanel::lista`: tres activos (uno pide atención, otra cumple hoy) y una suspendida, en dos tiendas.
Map<String, dynamic> listaJson() => {
      'hoy': '2026-11-03',
      'estados': {'activo': 'Activo', 'suspendido': 'Suspendido', 'retirado': 'Retirado', 'egreso': 'Egreso'},
      'gente': [
        {
          'id': 7, 'nombre': 'HENRY JOSE', 'apellido': 'MAURERA PEREZ', 'cedula': 'V12345678', 'cargo': 'DIRECTOR GENERAL', 'tienda_id': 19,
          'tienda': 'GHMOIL', 'empresa': 'GHM', 'estado': 'activo', 'foto': null, 'avisos': ['Vence en 3 días', 'Sin rostro'], 'cumple': null,
        },
        {
          'id': 8, 'nombre': 'Ana María', 'apellido': 'De León Rojas', 'cedula': 'V20111222', 'cargo': 'Vendedora', 'tienda_id': 17,
          'tienda': 'TECNOGHM', 'empresa': 'GHM', 'estado': 'activo',
          'foto': 'https://sistema.grupohmvenezuela.com/chat/mi-panel/colaboradores/foto/8?v=1699', 'avisos': [], 'cumple': 0,
        },
        {
          'id': 9, 'nombre': 'Luis', 'apellido': 'Pérez', 'cedula': 'V30999888', 'cargo': 'Chofer', 'tienda_id': 19, 'tienda': 'GHMOIL',
          'empresa': 'GHM', 'estado': 'activo', 'foto': null, 'avisos': [], 'cumple': null,
        },
        {
          'id': 10, 'nombre': 'Carla', 'apellido': 'Gómez', 'cedula': 'V15555444', 'cargo': 'Cajera', 'tienda_id': 17, 'tienda': 'TECNOGHM',
          'empresa': 'GHM', 'estado': 'suspendido', 'foto': null, 'avisos': [], 'cumple': null,
        },
      ],
      'tiendas': [
        {'id': 19, 'nombre': 'GHMOIL'},
        {'id': 17, 'nombre': 'TECNOGHM'},
      ],
    };

/// `EnMiPanel::ficha` de Henry.
Map<String, dynamic> fichaJson({bool subir = false}) => {
      'id': 7,
      'nombre': 'HENRY JOSE',
      'apellido': 'MAURERA PEREZ',
      'foto': null,
      'cargo': 'DIRECTOR GENERAL',
      'tienda': 'GHMOIL',
      'empresa': 'GHM',
      'estado': 'activo',
      'estado_texto': 'Activo',
      'contacto': {'telefono': '0414-1234567', 'whatsapp': 'https://wa.me/584141234567?text=Hola%20Henry', 'correo': ''},
      'proximo': [
        {'tipo': 'contrato', 'tono': 'aviso', 'titulo': 'El contrato vence en 3 días', 'detalle': 'El 6 nov 2026'},
        {'tipo': 'rostro', 'tono': 'aviso', 'titulo': 'Sin rostro registrado', 'detalle': 'No puede marcar asistencia con la cara hasta que se registre en Biometría'},
      ],
      'secciones': [
        {
          'clave': 'personal',
          'titulo': 'Datos personales',
          'filas': [
            {'rotulo': 'Cédula', 'valor': 'V12345678'},
            {'rotulo': 'Nacimiento', 'valor': '4 mar 1980'},
          ],
        },
        {
          'clave': 'contacto',
          'titulo': 'Contacto',
          'filas': [
            {'rotulo': 'Teléfono', 'valor': '0414-1234567'},
          ],
        },
        {'clave': 'banco', 'titulo': 'Datos bancarios', 'filas': []},
      ],
      'resumen': [
        {'clave': 'grupo', 'titulo': 'En el grupo', 'valor': '2 años y 8 meses', 'sub': 'Desde el 4 mar 2024', 'tono': null},
        {'clave': 'asistencia', 'titulo': 'Asistencia', 'valor': '96 %', 'sub': '2 tardanzas este mes', 'tono': 'aviso'},
        {'clave': 'documentos', 'titulo': 'Documentos', 'valor': '1', 'sub': 'falta: RIF', 'tono': 'aviso'},
      ],
      'detalles': {
        'grupo': {
          'titulo': 'Su tiempo en el grupo',
          'grupos': [
            {
              'titulo': 'Fechas',
              'filas': [
                {'t': 'Ingresó', 'd': 'Director general · GHM', 'm': '4 mar 2024', 'url': null, 'tono': null},
              ],
            },
          ],
        },
        'asistencia': {'titulo': 'Asistencia de Henry', 'nota': 'Las marcas del terminal de asistencia.', 'grupos': []},
        'documentos': {
          'titulo': 'Documentos de Henry',
          'grupos': [
            {
              'titulo': 'Le falta',
              'filas': [
                {'t': 'RIF', 'd': 'No hay ninguno subido', 'm': '', 'url': null, 'tono': 'aviso'},
              ],
            },
            {
              'titulo': 'Los que tiene',
              'filas': [
                {'t': 'Cédula ZZ', 'd': 'Cédula · 3 nov 2026', 'm': '', 'url': 'https://sistema.grupohmvenezuela.com/colaboradores/documentos/55/ver', 'tono': null},
              ],
            },
          ],
          'accion': subir ? 'subir' : null,
        },
      },
      'puede': {'subir_doc': subir},
      'tipos_doc': subir ? {'cedula': 'Cédula', 'rif': 'RIF', 'otro': 'Otro'} : [],
      'subir': subir ? 'https://sistema.grupohmvenezuela.com/colaboradores/7/documentos' : null,
      'web': 'https://sistema.grupohmvenezuela.com/colaboradores/7',
    };

Api apiColab(List<http.Request> pedidas, {bool subir = false, int fallos = 0, Map<String, dynamic>? resumen}) {
  var quedan = fallos;
  return Api(cliente: MockClient((r) async {
    pedidas.add(r);
    final p = r.url.path;
    if (p.endsWith('/colaboradores/resumen')) return respuestaJson(resumen ?? {'activos': 42, 'atencion': 3});
    if (p.endsWith('/colaboradores/lista')) return respuestaJson(listaJson());
    final f = RegExp(r'/colaboradores/ficha/(\d+)$').firstMatch(p)?.group(1);
    if (f != null) return f == '7' ? respuestaJson(fichaJson(subir: subir)) : respuestaJson({'message': 'Ese colaborador no existe.'}, 404);
    if (r.method == 'POST' && p.endsWith('/colaboradores/7/documentos')) {
      if (quedan-- > 0) {
        return respuestaJson({
          'message': 'El archivo no es válido.',
          'errors': {
            'archivo_doc': ['El archivo debe ser un PDF, un Word o una imagen.'],
          },
        }, 422);
      }
      return respuestaJson({'ok': true, 'msg': 'Documento subido.', 'id': 99});
    }
    return respuestaJson({'ok': false}, 404);
  }));
}

/// Un chip de la fila de arriba, que en el teléfono puede quedar fuera de la pantalla: se lleva a la vista y se toca.
Future<void> tocarChip(WidgetTester t, String clave) async {
  final f = find.byKey(ValueKey(clave));
  final fila = find.descendant(of: find.byKey(const ValueKey('c_chips')), matching: find.byType(Scrollable));
  if (f.evaluate().isEmpty) {
    // Puede haber quedado atrás: primero al principio de la fila, y de ahí hacia delante.
    await t.drag(fila, const Offset(1000, 0));
    await t.pumpAndSettle();
  }
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 80, scrollable: fila);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder get desplazableFicha => find.descendant(of: find.byKey(const ValueKey('c_ficha_lista')), matching: find.byType(Scrollable)).first;

String cuenta(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('c_cuenta'))).data!;

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  test('los nombres como la web: primer nombre, primer apellido entero, y sin las MAYÚSCULAS', () {
    expect(colabNombreCorto('HENRY JOSE', 'MAURERA PEREZ'), 'Henry Maurera');
    expect(colabNombreCorto('Ana María', 'De León Rojas'), 'Ana De León');
    expect(colabNombreCorto('JOSÉ', 'DE LA CRUZ PÉREZ'), 'José de la Cruz');
    expect(colabNombreCorto('Luis', ''), 'Luis');
    expect(colabBonito('Henry MAURERA'), 'Henry Maurera');
    expect(colabBonito('MARÍA DEL VALLE'), 'María del Valle', reason: 'las partículas de en medio van en minúscula');
    expect(colabBonito('ANA Y'), 'Ana Y', reason: 'una sola letra no cuenta como MAYÚSCULAS, como en la web');
  });

  test('Mi panel enciende «Colaboradores» cuando el servidor lo dice', () {
    expect(MiPanel.fromJson({'datos': {'secciones': {'colaboradores': true}}}).ve('colaboradores'), isTrue);
    expect(MiPanel.fromJson({'datos': {'secciones': {'colaboradores': false}}}).ve('colaboradores'), isFalse);
  });

  testWidgets('el botón de Mi panel dice los activos y cuántos piden atención', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    var abierto = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 170, child: BotonColaboradoresPanel(api: apiColab(pedidas), alTocar: () => abierto = true)))),
    ));
    expect(find.text('La gente del grupo'), findsOneWidget, reason: 'mientras llega, sin número');
    await tester.pumpAndSettle();
    expect(pedidas.single.url.path, endsWith('/mi-panel/colaboradores/resumen'));
    expect(find.text('42'), findsOneWidget);
    expect(find.text('3 piden atención'), findsOneWidget);
    await tester.tap(find.byType(BotonColaboradoresPanel));
    expect(abierto, isTrue);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 170, child: BotonColaboradoresPanel(key: const ValueKey('otro'), api: apiColab(pedidas, resumen: {'activos': 5, 'atencion': 0}), alTocar: () {})),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Activos, todo al día'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la cuadrícula: las caras activas, quién pide atención, y los filtros por estado, búsqueda y tienda', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    await tester.pumpWidget(MaterialApp(home: ColaboradoresPantalla(api: apiColab(pedidas))));
    await tester.pumpAndSettle();

    expect(pedidas.single.url.path, endsWith('/mi-panel/colaboradores/lista'));
    expect(cuenta(tester), '3 personas · 1 pide atención');
    expect(find.text('Henry Maurera'), findsOneWidget);
    expect(find.text('Ana De León'), findsOneWidget);
    expect(find.text('Luis Pérez'), findsOneWidget);
    expect(find.text('Carla Gómez'), findsNothing, reason: 'suspendida: no sale entre los activos');
    expect(find.text('Vence en 3 días'), findsOneWidget, reason: 'quien pide atención enseña su primer aviso');
    expect(find.text('Director general'), findsOneWidget, reason: 'el cargo sale siempre, y el aviso debajo (7 nov 2026)');
    expect(find.text('Chofer'), findsOneWidget);
    expect(find.byIcon(Icons.cake_outlined), findsOneWidget, reason: 'Ana cumple años hoy');
    final foto = tester.widget<Image>(find.descendant(of: find.byKey(const ValueKey('c_cara_8')), matching: find.byType(Image)));
    expect((foto.image as NetworkImage).url, '$apiBase/mi-panel/colaboradores/foto/8?v=1699', reason: 'la cara se pide con el token, no por la ruta de la web');

    // «Piden atención» deja solo a Henry; otra vez, a todos.
    await tocarChip(tester, 'c_atencion');
    expect(cuenta(tester), '1 persona');
    expect(find.text('Luis Pérez'), findsNothing);
    await tocarChip(tester, 'c_atencion');
    expect(cuenta(tester), '3 personas · 1 pide atención');

    // La búsqueda mira también la cédula.
    await tester.enterText(find.byKey(const ValueKey('c_q')), '30999');
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(cuenta(tester), '1 persona');
    expect(find.text('Luis Pérez'), findsOneWidget);
    await tester.tap(find.byTooltip('Borrar la búsqueda'));
    await tester.pumpAndSettle();
    expect(cuenta(tester), '3 personas · 1 pide atención');

    // Los estados: solo los que tienen a alguien (no hay retirados ni egresos).
    await tocarChip(tester, 'c_estado_suspendido');
    expect(find.text('Carla Gómez'), findsOneWidget);
    expect(cuenta(tester), '1 persona');
    await tocarChip(tester, 'c_estado_todos');
    expect(cuenta(tester), '4 personas · 1 pide atención');
    expect(find.byKey(const ValueKey('c_estado_retirado')), findsNothing);
    expect(find.byKey(const ValueKey('c_estado_egreso')), findsNothing);
    await tocarChip(tester, 'c_estado_activo');

    // La tienda: la hoja dice cuántos activos tiene cada una, y elegir una deja solo esa.
    await tocarChip(tester, 'c_tiendas');
    expect(find.text('Ver la gente de'), findsOneWidget);
    expect(find.text('2 activos'), findsOneWidget);
    expect(find.text('1 activo'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('c_tienda_17')));
    await tester.pumpAndSettle();
    expect(cuenta(tester), '1 persona');
    expect(find.text('Ana De León'), findsOneWidget);
    expect(find.text('TECNOGHM'), findsOneWidget, reason: 'el chip dice la tienda elegida');
    expect(tester.takeException(), isNull);
  });

  // 7 nov 2026 (el usuario): el estado del contrato en cada cara y un chip por estado, con su número.
  testWidgets('el contrato: vigente, por vencer, vencido o sin contrato, en la cara y en los chips', (tester) async {
    telefono(tester);
    final datos = listaJson();
    final gente = (datos['gente'] as List).cast<Map<String, dynamic>>();
    gente[0]['contrato'] = {'estado': 'por_vencer', 'vence': '2026-11-06', 'dias': 3, 'firmado': true};
    gente[1]['contrato'] = {'estado': 'vigente', 'vence': '2027-01-31', 'dias': 89, 'firmado': true};
    gente[2]['contrato'] = {'estado': 'sin', 'vence': null, 'dias': null, 'firmado': null};
    gente[2]['avisos'] = ['Sin contrato'];
    gente[3]['contrato'] = {'estado': 'vencido', 'vence': '2026-10-01', 'dias': -33, 'firmado': false};
    await tester.pumpWidget(MaterialApp(home: ColaboradoresPantalla(api: Api(cliente: MockClient((r) async => respuestaJson(datos))))));
    await tester.pumpAndSettle();

    // En la cara, debajo del cargo: por vencer y sin contrato; el vigente, nada.
    expect(find.descendant(of: find.byKey(const ValueKey('c_contrato_cara_7')), matching: find.text('Vence en 3 días')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('c_contrato_cara_9')), matching: find.text('Sin contrato')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_contrato_cara_8')), findsNothing);
    expect(find.text('Chofer'), findsOneWidget, reason: 'el cargo sigue a la vista');

    // Los chips cuentan solo los activos: la suspendida con el contrato vencido no sale.
    expect(find.byKey(const ValueKey('c_contrato_vencido')), findsNothing);
    await tocarChip(tester, 'c_contrato_sin');
    expect(cuenta(tester), '1 persona · 1 pide atención');
    expect(find.text('Luis Pérez'), findsOneWidget);
    expect(find.text('Henry Maurera'), findsNothing);
    await tocarChip(tester, 'c_contrato_sin');
    expect(cuenta(tester), '3 personas · 2 piden atención');
    await tocarChip(tester, 'c_contrato_vigente');
    expect(cuenta(tester), '1 persona');
    expect(find.text('Ana De León'), findsOneWidget);

    // Pasar a otro estado quita el filtro del contrato.
    await tocarChip(tester, 'c_estado_suspendido');
    expect(cuenta(tester), '1 persona');
    expect(find.text('Carla Gómez'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la ficha: quién es, cómo contactarlo, lo que viene, su resumen con el detalle y sus datos', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    await tester.pumpWidget(MaterialApp(home: ColaboradoresPantalla(api: apiColab(pedidas))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_cara_7')));
    await tester.pumpAndSettle();

    expect(pedidas.last.url.path, endsWith('/mi-panel/colaboradores/ficha/7'));
    expect(find.text('Henry Jose Maurera Perez'), findsOneWidget);
    expect(find.text('Director general · GHMOIL'), findsOneWidget);
    expect(find.text('Activo'), findsOneWidget, reason: 'el estado');
    expect(find.text('Lo que viene'), findsOneWidget);
    expect(find.text('El contrato vence en 3 días'), findsOneWidget);

    // Sin correo ni permiso de subir, esos dos botones no hacen nada; llamar y WhatsApp sí.
    InkWell boton(String k) => tester.widget<InkWell>(find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(InkWell)));
    expect(boton('c_llamar').onTap, isNotNull);
    expect(boton('c_whatsapp').onTap, isNotNull);
    expect(boton('c_correo').onTap, isNull);
    expect(boton('c_documento').onTap, isNull);
    expect(find.text('Su resumen'), findsOneWidget);
    expect(find.text('96 %'), findsOneWidget);
    expect(find.text('2 años y 8 meses'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('c_tema_documentos')), 200, scrollable: desplazableFicha);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_tema_documentos')));
    await tester.pumpAndSettle();
    expect(find.text('Documentos de Henry'), findsOneWidget);
    expect(find.text('Le falta'), findsOneWidget);
    expect(find.text('Cédula ZZ'), findsOneWidget);
    expect(find.byKey(const ValueKey('c_tema_subir')), findsNothing, reason: 'sin `documentos.subir`, la hoja no ofrece subir');
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Documentos de Henry'), findsNothing);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('c_sec_contacto')), 200, scrollable: desplazableFicha);
    await tester.pumpAndSettle();
    expect(find.text('Sus datos'), findsOneWidget);
    expect(find.text('V12345678'), findsOneWidget, reason: 'la primera sección sale abierta');
    expect(find.text('Datos bancarios'), findsNothing, reason: 'una sección sin filas no se enseña');
    expect(find.text('Teléfono'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('c_sec_contacto')));
    await tester.pumpAndSettle();
    expect(find.text('Teléfono'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('subir un documento: pide qué es y el archivo, dice el error del servidor y, al subirlo, la ficha se pone al día', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final dir = Directory.systemTemp.createTempSync('colab');
    addTearDown(() => dir.deleteSync(recursive: true));
    final foto = File('${dir.path}/cedula.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 40, height: 30)));
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    addTearDown(() => camaraDePrueba = null);

    await tester.pumpWidget(MaterialApp(home: ColaboradoresPantalla(api: apiColab(pedidas, subir: true, fallos: 1))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_cara_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_documento')));
    await tester.pumpAndSettle();
    expect(find.text('Documento para Henry Maurera'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('c_sub_enviar')));
    await tester.pump();
    expect(find.text('Elige qué documento es.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('c_tipo_cedula')));
    await tester.tap(find.byKey(const ValueKey('c_sub_enviar')));
    await tester.pump();
    expect(find.text('Toma una foto o elige el archivo.'), findsOneWidget);

    // Leer el archivo y mandarlo es E/S de verdad: se le deja correr a ratos, y entre rato y rato se pinta.
    Future<void> esperar(bool Function() listo) async {
      for (var i = 0; i < 150 && !listo(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    await tester.tap(find.byKey(const ValueKey('c_sub_cam')));
    await esperar(() => find.byKey(const ValueKey('c_sub_elegido')).evaluate().isNotEmpty);
    expect(find.byKey(const ValueKey('c_sub_elegido')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('c_sub_nombre')), 'Cédula vigente');

    await tester.tap(find.byKey(const ValueKey('c_sub_enviar')));
    await esperar(() => find.text('El archivo debe ser un PDF, un Word o una imagen.').evaluate().isNotEmpty);
    expect(find.text('El archivo debe ser un PDF, un Word o una imagen.'), findsOneWidget, reason: 'el 422 dice qué le pasa al archivo');

    await tester.tap(find.byKey(const ValueKey('c_sub_enviar')));
    await esperar(() => find.byKey(const ValueKey('c_sub_enviar')).evaluate().isEmpty);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_sub_enviar')), findsNothing, reason: 'la hoja se cierra');
    expect(find.text('Documento subido.'), findsOneWidget);

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/mi-panel/colaboradores/7/documentos'));
    final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('name="tipo_doc"\r\n\r\ncedula\r\n'));
    // Un valor con tildes lleva su propio `content-type` en la parte: se mira el nombre y el valor por separado.
    expect(cuerpo, contains('name="nombre_visible_doc"'));
    expect(cuerpo, contains('\r\n\r\nCédula vigente\r\n'));
    expect(cuerpo, contains('name="archivo_doc"; filename="cedula_'));
    expect(cuerpo, contains('content-type: image/jpeg'));
    expect(pedidas.where((r) => r.url.path.endsWith('/colaboradores/ficha/7')).length, 2, reason: 'la ficha se vuelve a pedir con el documento nuevo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('expediente documental seccionado: chip naranja, pestañas Recibos/Contratos/Anticipos/Otros y escaneo Q1', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final dir = Directory.systemTemp.createTempSync('colab_exp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final foto = File('${dir.path}/recibo.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 40, height: 30)));
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    addTearDown(() => camaraDePrueba = null);

    var reciboSubido = false;
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      final p = r.url.path;
      if (p.endsWith('/colaboradores/lista')) {
        final base = listaJson();
        final gente = List<Map<String, dynamic>>.from(base['gente'] as List);
        gente[0] = {
          ...gente[0],
          'docs_faltantes': {
            'recibos_faltantes': 1,
            'anticipos_faltantes': 1,
            'anticipos_mostrar': true,
            'total_faltantes': 2,
            'en_naranja': true,
            'etiqueta': 'Falta 1 recibo y 1 anticipo',
          },
        };
        return respuestaJson({...base, 'docs_pendientes': 1, 'gente': gente});
      }
      if (p.endsWith('/colaboradores/ficha/7')) {
        final base = fichaJson(subir: true);
        final res = List<Map<String, dynamic>>.from(base['resumen'] as List);
        res[2] = {
          'clave': 'documentos',
          'titulo': 'Documentos',
          'valor': reciboSubido ? '2' : '1',
          'sub': reciboSubido ? 'Falta 1 anticipo' : 'Falta 1 recibo y 1 anticipo',
          'tono': 'naranja',
          'alerta_naranja': true,
          'etiqueta_naranja': reciboSubido ? 'Falta 1 anticipo' : 'Falta 1 recibo y 1 anticipo',
        };
        return respuestaJson({
          ...base,
          'tipos_doc': {
            'recibo_pago': 'Recibo de pago',
            'anticipo_prestaciones': 'Anticipo de prestaciones',
            'contrato': 'Contrato',
            'otro': 'Otro',
          },
          'proximo': [
            {'tipo': 'documento', 'tono': 'naranja', 'titulo': 'Faltan documentos obligatorios', 'detalle': 'Falta 1 recibo y 1 anticipo'},
          ],
          'resumen': res,
          'expediente_docs': {
            'recordatorio_recibo': 'El recibo debe estar firmado y debe tener la huella del colaborador y de RRHH.',
            'sin_fecha_ingreso': false,
            'fecha_ingreso': '2025-11-01',
            'hoy': '2026-11-23',
            'recibos': {
              'total_obligatorios': 1,
              'cargados': reciboSubido ? 1 : 0,
              'faltantes': reciboSubido ? 0 : 1,
              'anios': [
                {'anio': 2026, 'total': 1, 'cargados': reciboSubido ? 1 : 0, 'faltantes': reciboSubido ? 0 : 1},
              ],
              'meses': [
                {
                  'clave': '2026-11',
                  'anio': 2026,
                  'mes': 11,
                  'mes_nombre': 'Noviembre',
                  'titulo': 'Noviembre 2026',
                  'faltantes': reciboSubido ? 0 : 1,
                  'cargados': reciboSubido ? 1 : 0,
                  'q1': {
                    'clave': '2026-11-Q1',
                    'anio': 2026,
                    'mes': 11,
                    'quincena': 1,
                    'codigo': 'Q1',
                    'rango': '1–15 Nov 2026',
                    'obligatorio': true,
                    'cargado': reciboSubido,
                    'faltante': !reciboSubido,
                    'doc': reciboSubido
                        ? {'id': 123, 'nombre': 'Recibo Nov Q1', 'url': 'https://sistema.grupohmvenezuela.com/colaboradores/documentos/123/ver'}
                        : null,
                  },
                  'q2': null,
                },
              ],
              'sueltos': [],
            },
            'contratos': {
              'total': 1,
              'generados': [
                {
                  'id': 12,
                  'desde': '05 Oct 2026',
                  'hasta': '05 Abr 2027',
                  'empresa': 'GHM',
                  'cargo': 'Director',
                  'estado': 'vigente',
                  'dias': 133,
                  'firmado_empresa': true,
                  'firmado_trabajador': false,
                  'pdf_url': 'https://sistema.grupohmvenezuela.com/contratos/12/pdf',
                },
              ],
              'adjuntos': [],
            },
            'anticipos': {
              'mostrar': true,
              'total_obligatorios': 1,
              'cargados': 0,
              'faltantes': 1,
              'anios': [
                {'anio': 2025, 'fecha_apertura': '10 dic 2025', 'obligatorio': true, 'cargado': false, 'faltante': true, 'doc': null},
              ],
            },
            'otros': [
              {'id': 50, 'tipo': 'otro', 'tipo_texto': 'Otro', 'nombre': 'Constancia', 'descripcion': '', 'fecha_mostrar': '29/08/2026', 'url': 'https://sistema.grupohmvenezuela.com/colaboradores/documentos/50/ver'},
            ],
            'resumen': {
              'total_faltantes': reciboSubido ? 1 : 2,
              'en_naranja': true,
              'etiqueta_faltantes': reciboSubido ? 'Falta 1 anticipo' : 'Falta 1 recibo y 1 anticipo',
            },
          },
        });
      }
      if (r.method == 'POST' && p.endsWith('/colaboradores/7/documentos')) {
        reciboSubido = true;
        return respuestaJson({'ok': true, 'msg': 'Documento subido.', 'id': 123});
      }
      return respuestaJson({'ok': false}, 404);
    }));

    await tester.pumpWidget(MaterialApp(home: ColaboradoresPantalla(api: api)));
    await tester.pumpAndSettle();

    // En la lista: aparece la pastilla naranja en la cara de Henry y el chip naranja «Faltan docs» filtra por ella.
    expect(find.byKey(const ValueKey('c_docs_nar_7')), findsOneWidget);
    await tocarChip(tester, 'c_docs_nar');
    expect(find.byKey(const ValueKey('c_docs_nar')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_cara_7')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_cara_8')), findsNothing);

    // Abrir la ficha: aparece la pastilla naranja en el tema Documentos y al tocarla abre el expediente seccionado.
    await tester.tap(find.byKey(const ValueKey('c_cara_7')));
    await tester.pumpAndSettle();
    await tester.drag(desplazableFicha, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_tema_doc_nar')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('c_tema_documentos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_exp_recordatorio')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_exp_tab_recibos')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_exp_tab_contratos')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_exp_tab_anticipos')), findsOneWidget);
    expect(find.byKey(const ValueKey('c_exp_tab_otros')), findsOneWidget);

    // Navegar a Contratos, Anticipos y volver a Recibos.
    await tester.tap(find.byKey(const ValueKey('c_exp_tab_contratos')));
    await tester.pumpAndSettle();
    expect(find.text('05 Oct 2026 – 05 Abr 2027'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('c_exp_tab_anticipos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_exp_tab_anticipos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_exp_subir_ant_2025')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('c_exp_tab_recibos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_exp_tab_recibos')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('c_exp_subir_2026-11-Q1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_exp_subir_2026-11-Q1')), findsOneWidget);

    // Escanear Q1: abre _HojaSubir prellenado con recibo_pago + 2026/11/Q1 y envía los campos de período.
    await tester.tap(find.byKey(const ValueKey('c_exp_subir_2026-11-Q1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('c_sub_recordatorio')), findsOneWidget);

    Future<void> esperar(bool Function() listo) async {
      for (var i = 0; i < 150 && !listo(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    await tester.ensureVisible(find.byKey(const ValueKey('c_sub_cam')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_sub_cam')));
    await esperar(() => find.byKey(const ValueKey('c_sub_elegido')).evaluate().isNotEmpty);
    await tester.ensureVisible(find.byKey(const ValueKey('c_sub_enviar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('c_sub_enviar')));
    await esperar(() => find.byKey(const ValueKey('c_sub_enviar')).evaluate().isEmpty);
    await tester.pumpAndSettle();

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('name="tipo_doc"\r\n\r\nrecibo_pago\r\n'));
    expect(cuerpo, contains('name="periodo_anio"\r\n\r\n2026\r\n'));
    expect(cuerpo, contains('name="periodo_mes"\r\n\r\n11\r\n'));
    expect(cuerpo, contains('name="periodo_quincena"\r\n\r\n1\r\n'));
    expect(find.byKey(const ValueKey('c_exp_ver_2026-11-Q1')), findsOneWidget, reason: 'la hoja se actualiza en vivo al subir');
    expect(tester.takeException(), isNull);
  });
}
