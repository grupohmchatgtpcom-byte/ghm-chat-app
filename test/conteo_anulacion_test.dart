import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/modelos/conteo.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:chat_ghm/pantallas/conteo_herramienta.dart';
import 'package:chat_ghm/pantallas/conteo_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Lo que le faltaba a la app del conteo de inventario (0.9.37, el servidor desde el 12 nov 2026 a las 10:53), contra lo que
// mandan `ConteoEnMiPanel::tarjeta` y `detalle` (`anulacion`, `solicitud_anulacion`), `InventoryCountController::store`
// (`por_contar` y `soporte`), `ConteoEnMiPanel::paraContar` (el 403 del tope) y `HerramientaConteo::inicio` (`tope`):
// `InventoryCountAnularTest`, `InventoryCountSolicitudAnulacionTest`, `ConteoTopeContandoTest`,
// `ConteoTerminarConTodoContadoTest` y `ConteoBorradorSoporteTest` en el servidor.

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

const _anulacion = {
  'quien': 'Marcos Díaz',
  'cuando': '12/11/2026 10:53 am',
  'motivo': 'Se contó la tienda equivocada',
  'detalle': 'Estaba «Aplicado: stock ajustado». Se reversó el ajuste de stock SA2026/0012 (#880, 2 productos). Se le quitó la deuda de \$20,00 a Luis Gómez.',
};

const _solicitud = {'quien': 'Ana Pérez', 'cuando': '12/11/2026 9:10 am', 'motivo': 'Conté el depósito de otra tienda'};

const _aprobarJson = {
  'clave': 'aprobar_anulacion',
  'etiqueta': '✅ Aprobar anulación',
  'estilo': 'peligro',
  'ayuda': 'La pidió Ana Pérez (12/11/2026 9:10 am): «Conté el depósito de otra tienda». Se anula con ese motivo. Se cierra sin tocar el stock. No se puede deshacer.',
  'pide_texto': false,
};

const _rechazarJson = {
  'clave': 'rechazar_anulacion',
  'etiqueta': 'Rechazar la solicitud',
  'estilo': 'aviso',
  'pregunta': 'Por qué no se anula',
  'obligatoria': true,
  'max': 1000,
  'ayuda': 'El conteo sigue en su paso y se le avisa a Ana Pérez.',
  'pide_texto': true,
};

const _anularJson = {
  'clave': 'anular',
  'etiqueta': '⛔ Anular por Dirección',
  'estilo': 'peligro',
  'pregunta': 'Motivo de la anulación',
  'obligatoria': true,
  'max': 1000,
  'ayuda': 'Se cierra sin tocar el stock. No se puede deshacer.',
  'pide_texto': true,
};

const _solicitarJson = {
  'clave': 'solicitar_anulacion',
  'etiqueta': 'Solicitar anulación',
  'estilo': 'aviso',
  'pregunta': 'Por qué hay que anular este conteo',
  'obligatoria': true,
  'max': 1000,
  'ayuda': 'Se le pide a Dirección que lo anule; mientras decide, el conteo sigue en su paso. Si lo anula: se cierra sin tocar el stock. No se puede deshacer.',
  'pide_texto': true,
};

const _aceptarJson = {
  'clave': 'aceptar',
  'etiqueta': '👍 Aceptar el conteo',
  'estilo': 'principal',
  'pregunta': 'Tu observación',
  'obligatoria': true,
  'pide_texto': true,
};

/// Una tarjeta o la hoja de `ConteoEnMiPanel`, con lo de la anulación.
Map<String, dynamic> conteoJson({
  String clave = 'pendiente_aprobacion',
  String texto = 'Por aceptar en la tienda',
  String color = 'info',
  int fase = 2,
  List<Map<String, dynamic>> acciones = const [],
  Map<String, dynamic>? anulacion,
  Map<String, dynamic>? solicitud,
  Map<String, dynamic>? rechazoAnulacion,
  Map<String, dynamic>? porContar,
  List<Map<String, dynamic>>? historial,
  double deuda = 20,
  bool conLineas = true,
}) =>
    {
      'success': true,
      'id': 53,
      'numero': 'Conteo #53',
      'tienda': 'GHMOIL',
      'ubicacion_id': 4,
      'supervisor': 'Ana Pérez',
      'fecha': '28/10/2026 3:10 pm',
      'hace': 'hace 2 h',
      'fase': {'numero': fase, 'nombre': fase == 6 ? 'Cerrado' : 'Revisión de la tienda', 'color': color},
      'estado': {'clave': clave, 'texto': texto, 'color': color, 'detalle': ''},
      'anulacion': anulacion,
      'solicitud_anulacion': solicitud,
      if (rechazoAnulacion != null) 'rechazo_anulacion': rechazoAnulacion,
      'productos': 2,
      'faltante_u': 2,
      'sobrante_u': 0,
      'monto_faltante': 20,
      'monto_sobrante': 0,
      'neta': -20,
      'por_contar': porContar,
      'lider': 'Luis Gómez',
      'es_mio': true,
      'por_hacer': false,
      'acciones': acciones,
      'link': '/inventory-counts/53',
      'notas': '',
      'lineas': conLineas
          ? [
              {
                'id': 900,
                'producto': 'Aceite 20W50',
                'imagen': null,
                'sku': 'AC-20',
                'unidad': 'Und',
                'sistema': 5,
                'contado_supervisor': 3,
                'diferencia_supervisor': -2,
                'contado': 3,
                'diferencia': -2,
                'corregida': false,
                'precio': 10,
                'monto': 20,
                'caja': 'faltante',
                'puede_quitar': false,
                'observacion': '',
                'obs_operaciones': '',
                'editado_por': null,
                'editado_at': null,
                'fotos': [
                  {'path': 'inventory_count/${'a1B2' * 10}.jpg', 'url': 'https://web/x', 'thumb': 'https://web/x?thumb=1', 'fecha': '28/10/2026 3:00 pm'},
                ],
              },
            ]
          : [],
      'totales': {
        'productos': 1,
        'faltante_u': 2,
        'sobrante_u': 0,
        'monto_faltante': 20,
        'monto_sobrante': 0,
        'neta': -20,
        'faltantes': 1,
        'sobrantes': 0,
        'exactos': 0,
        'supervisor_faltante_u': 2,
        'supervisor_sobrante_u': 0,
        'supervisor_monto_faltante': 20,
        'supervisor_monto_sobrante': 0,
        'supervisor_neta': -20,
        'deuda': deuda,
      },
      'flujo': {
        'creado': '28/10/2026 1:00 pm',
        'supervisor': 'Ana Pérez',
        'finalizado': '28/10/2026 3:00 pm',
        'responsable': 'Luis Gómez',
        'aceptado': null,
        'sin_revision': false,
        'analisis': null,
        'aprobado': null,
        'rechazo': null,
        'devolucion': null,
        'cierre': null,
      },
      'historial': historial ??
          [
            {'que': 'Conteo abierto', 'quien': 'Ana Pérez', 'cuando': '28/10/2026 1:00 pm', 'nota': ''},
            {'que': 'Terminado', 'quien': '', 'cuando': '28/10/2026 3:00 pm', 'nota': ''},
          ],
      'puede_editar_cantidad': false,
      'exactos_libres': [],
      'pdf': null,
      'pdfs': [],
      'csv': {'url': '', 'archivo': ''},
      'puede_eliminar': false,
      'sin_lider': false,
      'aviso_lider': null,
    };

/// Lo de dentro de un bloque de la hoja (por su llave).
Finder dentro(String llave, Finder f) => find.descendant(of: find.byKey(ValueKey(llave)), matching: f);

void main() {
  group('la hoja de Mi panel', () {
    testWidgets('anulado: la barra apagada, el estado en rojo con quién, el motivo y lo reversado; sin «Ahora» ni deuda', (tester) async {
      telefono(tester);
      final semantica = tester.ensureSemantics();
      final d = conteoJson(
        clave: 'anulado',
        texto: 'Anulado por Dirección',
        color: 'danger',
        fase: 6,
        anulacion: _anulacion,
        deuda: 0,
        historial: [
          {'que': 'Conteo abierto', 'quien': 'Ana Pérez', 'cuando': '28/10/2026 1:00 pm', 'nota': ''},
          {'que': 'Aplicado: stock ajustado', 'quien': 'Luis Gómez', 'cuando': '29/10/2026 9:00 am', 'nota': 'Su ajuste de stock se reversó al anularlo.'},
          {'que': 'Anulado por Dirección', 'quien': 'Marcos Díaz', 'cuando': '12/11/2026 10:53 am', 'nota': 'Se contó la tienda equivocada'},
        ],
      );
      final api = Api(cliente: MockClient((r) async => respuestaJson(d)));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();

      // Ninguna fase hecha ni actual: todas apagadas con su número, como la web.
      for (final f in ['Conteo', 'Revisión de la tienda', 'Revisión de Operaciones', 'Aprobación administrativa', 'Ajuste de stock']) {
        expect(find.bySemanticsLabel('$f: anulado'), findsOneWidget, reason: f);
      }
      expect(find.text('✓'), findsNothing, reason: 'nada queda hecho');
      expect(find.text('Anulado por Dirección'), findsWidgets, reason: 'el estado, en rojo');
      expect(dentro('cn_anulado', find.text('Marcos Díaz · 12/11/2026 10:53 am')), findsOneWidget);
      expect(dentro('cn_anulado', find.text('Se contó la tienda equivocada')), findsOneWidget);
      expect(dentro('cn_anulado', find.textContaining('Se reversó el ajuste de stock SA2026/0012')), findsOneWidget, reason: 'en la hoja, lo que se deshizo');

      final hoja = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Lo que ha pasado'), 250, scrollable: hoja);
      expect(find.textContaining('Ahora', findRichText: true), findsNothing, reason: 'cerrado: no le toca a nadie');
      await tester.scrollUntilVisible(find.text('Diferencia neta'), 250, scrollable: hoja);
      expect(find.textContaining('Sin deuda para el líder', findRichText: true), findsNothing, reason: 'un anulado no deja deuda');
      expect(find.textContaining('se le carga', findRichText: true), findsNothing);
      expect(find.text('Cerrado: lo anuló Dirección.'), findsOneWidget, reason: 'el pie dice quién lo tiene');
      semantica.dispose();
      expect(tester.takeException(), isNull);
    });

    testWidgets('la solicitud pendiente: Dirección la ve con lo que falta y la responde desde el pie', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final d = conteoJson(clave: 'aprobado', texto: 'Aprobado: por ajustar el stock', color: 'warning', fase: 5, solicitud: _solicitud, acciones: [
        {'clave': 'aplicar', 'etiqueta': '✅ Aplicar ajuste de stock', 'estilo': 'principal', 'pide_texto': false},
        _aprobarJson,
        _rechazarJson,
      ]);
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return respuestaJson({'success': true, 'msg': 'Solicitud rechazada.', 'detalle': conteoJson(clave: 'aprobado', fase: 5)});
        return respuestaJson(d);
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();

      expect(dentro('cn_solicitud', find.text('Anulación pedida a Dirección')), findsOneWidget);
      expect(dentro('cn_solicitud', find.text('Ana Pérez · 12/11/2026 9:10 am')), findsOneWidget);
      expect(dentro('cn_solicitud', find.text('Conté el depósito de otra tienda')), findsOneWidget);
      expect(dentro('cn_solicitud', find.text('Apruébala o recházala con los botones de abajo.')), findsOneWidget);
      expect(find.text('✅ Aprobar anulación'), findsOneWidget, reason: 'aprobar y rechazar van en el pie');
      expect(find.text('Rechazar la solicitud'), findsOneWidget);

      final hoja = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Lo que ha pasado'), 250, scrollable: hoja);
      expect(find.textContaining('Y Dirección tiene que responder la solicitud de anulación.', findRichText: true), findsOneWidget);

      await tester.tap(find.text('Rechazar la solicitud'));
      await tester.pumpAndSettle();
      expect(find.text('Por qué no se anula'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'El conteo está bien');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/mi-panel/conteos/53/accion'));
      expect(envio.bodyFields, {'accion': 'rechazar_anulacion', 'nota': 'El conteo está bien'});
      expect(find.text('Solicitud rechazada.'), findsOneWidget);
    });

    testWidgets('quien participa la pide desde su bloque al final, y Dirección anula desde el suyo: ninguno en el pie', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      var acciones = <Map<String, dynamic>>[_aceptarJson, _solicitarJson];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return respuestaJson({'success': true, 'msg': 'Se le pidió a Dirección.', 'detalle': conteoJson(solicitud: _solicitud)});
        return respuestaJson(conteoJson(acciones: acciones));
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();

      expect(find.text('👍 Aceptar el conteo'), findsOneWidget, reason: 'el paso, en el pie');
      final hoja = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_anulacion')), 300, scrollable: hoja);
      await tester.pumpAndSettle();
      expect(dentro('cn_anulacion', find.text('¿Este conteo está mal?')), findsOneWidget);
      expect(dentro('cn_anulacion', find.textContaining('Se le pide a Dirección que lo anule')), findsOneWidget);
      expect(find.text('Solicitar anulación'), findsOneWidget, reason: 'solo en su bloque, no en el pie');
      await tester.tap(dentro('cn_anulacion', find.text('Solicitar anulación')));
      await tester.pumpAndSettle();
      expect(find.text('Por qué hay que anular este conteo'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirmar')).onPressed, isNull, reason: 'el motivo es obligatorio');
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Conté el depósito de otra tienda');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      expect(pedidas.lastWhere((r) => r.method == 'POST').bodyFields, {'accion': 'solicitar_anulacion', 'nota': 'Conté el depósito de otra tienda'});
      await tester.scrollUntilVisible(find.text('Anulación pedida a Dirección'), -300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Anulación pedida a Dirección'), findsOneWidget, reason: 'la hoja se repinta con la solicitud');

      // Dirección: «Anular por Dirección», en su bloque.
      acciones = [_anularJson];
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();
      expect(find.text('Cerrar'), findsOneWidget, reason: 'nada más que decidir en el pie');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_anulacion')), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(dentro('cn_anulacion', find.text('Anular por Dirección')), findsOneWidget);
      expect(dentro('cn_anulacion', find.text('Se cierra sin tocar el stock. No se puede deshacer.')), findsOneWidget);
      expect(dentro('cn_anulacion', find.text('⛔ Anular por Dirección')), findsOneWidget);
    });

    testWidgets('la última solicitud rechazada, si el servidor la manda', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(conteoJson(rechazoAnulacion: {
            'pidio': 'Ana Pérez',
            'pedida': '12/11/2026 9:10 am',
            'motivo_pedida': 'Conté el depósito de otra tienda',
            'quien': 'Marcos Díaz',
            'cuando': '12/11/2026 9:40 am',
            'motivo': 'El conteo está bien',
          }))));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();
      expect(dentro('cn_rechazo_anulacion', find.text('Solicitud de anulación rechazada')), findsOneWidget);
      expect(dentro('cn_rechazo_anulacion', find.text('Lo rechazó Marcos Díaz · 12/11/2026 9:40 am · la pidió Ana Pérez · 12/11/2026 9:10 am')), findsOneWidget);
      expect(dentro('cn_rechazo_anulacion', find.text('El conteo está bien')), findsOneWidget);
    });

    testWidgets('terminar desde la hoja con productos de la tienda sin contar: dice cuántos y no manda nada', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson(conteoJson(clave: 'abierto', texto: 'Abierto: contando', color: 'default', fase: 1, porContar: {'mas': 11, 'menos': 1}, acciones: const [
          {'clave': 'finalizar', 'etiqueta': '🏁 Terminar el conteo', 'estilo': 'secundario', 'pide_texto': false},
        ]));
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('🏁 Terminar el conteo'));
      await tester.pumpAndSettle();
      expect(find.text('Todavía no se puede terminar'), findsOneWidget);
      expect(find.text('Faltan 12 productos de la tienda por contar. Agrégalos y cuéntalos en la pantalla de contar, con 0 si no hay ninguno.'), findsOneWidget);
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('la tarjeta: «Anulación pedida» y la solicitud; la del anulado, con quién y su motivo', (tester) async {
    telefono(tester);
    final inicio = {
      'ok': true,
      'titulo': 'Conteo de inventario',
      'vistas': [
        {'clave': 'por_ajustar', 'nombre': 'Por ajustar', 'ayuda': ''},
        {'clave': 'cerrados', 'nombre': 'Cerrados', 'ayuda': ''},
      ],
      'fases': [
        {'numero': 1, 'nombre': 'Conteo'},
      ],
      'puede_crear': false,
      'vista': 'por_ajustar',
      'conteos': {'por_ajustar': 1, 'cerrados': 1},
      'items': [
        conteoJson(clave: 'aprobado', texto: 'Aprobado: por ajustar el stock', color: 'warning', fase: 5, solicitud: _solicitud)..['id'] = 53,
        conteoJson(clave: 'anulado', texto: 'Anulado por Dirección', color: 'danger', fase: 6, anulacion: _anulacion)
          ..['id'] = 54
          ..['numero'] = 'Conteo #54',
      ],
      'mas': false,
      'ubicaciones': [],
    };
    final api = Api(cliente: MockClient((r) async => respuestaJson(inicio)));
    await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Anulación pedida'), findsOneWidget, reason: 'el sello de la tarjeta');
    expect(find.text('Anulación pedida a Dirección'), findsOneWidget);
    expect(find.text('Conté el depósito de otra tienda'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Conteo #54'), 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Se contó la tienda equivocada'), findsOneWidget);
    expect(find.textContaining('Se reversó el ajuste'), findsNothing, reason: 'en la tarjeta, sin lo reversado: eso va en la hoja');
    expect(tester.takeException(), isNull);
  });

  test('el modelo: anulado es un cerrado más, con quién lo tiene, y sus botones no son de la tarjeta', () {
    expect(quienSigueConteo({'estado': {'clave': 'anulado'}}), 'Cerrado: lo anuló Dirección.');
    expect(conteoCerrado('anulado'), isTrue);
    expect(conteoCerrado('aprobado'), isFalse);
    expect(porContarDeConteo({'por_contar': {'mas': 3, 'menos': 2}}), 5);
    expect(porContarDeConteo({'por_contar': null}), 0, reason: 'un servidor de antes no lo manda');
    expect(pasoDeLaTarjeta({'acciones': [_anularJson, _solicitarJson]}), isNull);
    expect(colorDelPaso(_anularJson), const Color(0xFFB91C1C));
    expect(colorDelPaso(_solicitarJson), const Color(0xFFC2410C));
  });

  group('contar en el teléfono', () {
    Map<String, dynamic> contarJson({int? deLaTienda}) => {
          'success': true,
          'puede_crear': true,
          'motivo': null,
          'conteo': {
            'id': 61,
            'numero': 'Conteo #61',
            'ubicacion_id': 4,
            'tienda': 'GHMOIL',
            'cuenta_por_empaque': false,
            'notas': '',
            'supervisor': 'Ana Pérez',
            'es_mio': true,
            'de_la_tienda': deLaTienda,
            'lineas': [
              {
                'product_id': 77,
                'variation_id': 501,
                'system_qty_snapshot': 5,
                'counted_qty': 3,
                'observacion': '',
                'fotos': ['inventory_count/f.jpg'],
                'nombre': 'Aceite 20W50',
                'sku': 'AC-20',
                'unidad': 'Und',
                'precio': 10,
                'miniaturas': [],
              },
            ],
          },
          'ubicaciones': [
            {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
          ],
          'titulo': 'Conteo #61',
          'bloqueo': null,
          'grupos_ficha': ['Conteo de inventario'],
        };

    test('cada guardado trae lo de la tienda por contar; un servidor de antes no, y se sigue con la cuenta de aquí', () async {
      var conPorContar = true;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson(deLaTienda: 30));
        return respuestaJson({'success': true, 'inventory_count_id': 61, if (conPorContar) 'por_contar': {'mas': 7, 'menos': 2}});
      }));
      final e = ConteoContarEstado(api: api, id: 61);
      await e.abrir();
      expect(e.deLaTienda, 30);
      e.poner(e.lineas.single, 4);
      expect(await e.guardarYa(), isTrue);
      expect(e.deLaTienda, 9, reason: 'la cuenta del servidor: 7 con stock y 2 en negativo');
      conPorContar = false;
      e.poner(e.lineas.single, 5);
      expect(await e.guardarYa(), isTrue);
      expect(e.deLaTienda, 9);
      e.dispose();
    });

    test('«Guardar borrador»: primero lo pendiente, y después lo que hay con `soporte`, aunque no quede nada pendiente', () async {
      final guardados = <Map<String, dynamic>>[];
      var soporte = 'enviado';
      var falla = false;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson());
        guardados.add(jsonDecode(r.body) as Map<String, dynamic>);
        if (falla) return respuestaJson({'success': false, 'msg': 'Ocurrió un error al guardar el conteo: falla.'});
        final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
        return respuestaJson({'success': true, 'inventory_count_id': 61, 'por_contar': {'mas': 1, 'menos': 0}, if (cuerpo['soporte'] == 1) 'soporte': soporte});
      }));
      final e = ConteoContarEstado(api: api, id: 61);
      await e.abrir();
      e.poner(e.lineas.single, 4);
      var r = await e.guardarBorrador();
      expect(r, (texto: 'Borrador guardado y enviado al grupo.', mal: false));
      expect(guardados, hasLength(2));
      expect(guardados[0].containsKey('soporte'), isFalse, reason: 'lo pendiente, como siempre');
      expect(guardados[1]['soporte'], 1);
      expect(guardados[1]['inventory_count_id'], 61);
      expect(((guardados[1]['lines'] as List).single as Map)['counted_qty'], 4.0);
      expect(e.sucio, isFalse);

      // Sin nada pendiente, igual se manda (es lo que hay).
      soporte = 'reciente';
      r = await e.guardarBorrador();
      expect(guardados, hasLength(3));
      expect(guardados.last['soporte'], 1);
      expect(r.texto, 'Borrador guardado. Su soporte ya salió al grupo hace menos de un minuto.');
      soporte = 'sin_grupo';
      expect((await e.guardarBorrador()).texto, 'Borrador guardado. Ninguna regla manda este soporte a un grupo del chat.');
      soporte = '';
      expect((await e.guardarBorrador()).texto, 'Borrador guardado.', reason: 'un servidor de antes no dice nada del soporte');

      falla = true;
      r = await e.guardarBorrador();
      expect(r.mal, isTrue);
      expect(r.texto, startsWith('No se pudo guardar el borrador: Ocurrió un error al guardar el conteo: falla.'));
      expect(e.enviandoBorrador, isFalse);
      e.dispose();
    });

    testWidgets('la pantalla: «Reconocer», «Buscar» y «Terminar» abajo, «💾 Guardar borrador» al final y lo de la tienda al terminar', (tester) async {
      // 360 × 800 dp con la letra al 130 %: la barra de tres cabe.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final semantica = tester.ensureSemantics();
      final cuerpos = <Map<String, dynamic>>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson(deLaTienda: 4));
        final c = jsonDecode(r.body) as Map<String, dynamic>;
        cuerpos.add(c);
        return respuestaJson({'success': true, 'inventory_count_id': 61, 'por_contar': {'mas': 3, 'menos': 0}, if (c['soporte'] == 1) 'soporte': 'enviado'});
      }));
      await tester.pumpWidget(MaterialApp(
        builder: (context, hijo) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: hijo!),
        home: ContarConteoPantalla(api: api, id: 61, local: AlmacenEnMemoria(), miId: 3),
      ));
      await tester.pumpAndSettle();
      for (final k in ['cc_reconocer', 'cc_buscar', 'cc_terminar']) {
        final caja = tester.getRect(find.byKey(ValueKey(k)));
        expect(caja.left >= 0 && caja.right <= 360, isTrue, reason: '$k cabe ($caja)');
        expect(caja.height, greaterThanOrEqualTo(48), reason: 'se toca con el pulgar');
      }
      expect(find.bySemanticsLabel('Reconocer el producto con la cámara'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'nada se desborda');

      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('💾 Guardar borrador'), 200, scrollable: lista);
      await tester.pumpAndSettle();
      expect(find.textContaining('que esté contado todo lo de la tienda'), findsOneWidget);
      await tester.tap(find.text('💾 Guardar borrador'));
      await tester.pumpAndSettle();
      expect(cuerpos.single['soporte'], 1, reason: 'nada pendiente: solo el de la marca');
      expect(find.text('Borrador guardado y enviado al grupo.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cc_terminar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cc_falta_tienda')), findsOneWidget);
      expect(find.text('Quedan 3 productos de la tienda sin agregar: agrégalos con «Buscar» y cuéntalos, con 0 si no hay ninguno. Sin eso, el sistema no deja terminar.'),
          findsOneWidget, reason: 'la cuenta del último guardado');
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '🏁 Terminar el conteo')).onPressed, isNotNull,
          reason: 'no se apaga: manda la cuenta del sistema al terminar');
      semantica.dispose();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('con dos «Contando», un conteo nuevo no se abre: lo dice como lo que es', (tester) async {
      telefono(tester);
      const tope = 'Ya tienes 2 conteos en «Contando»: #12 (Tienda A) y #15 (Tienda B, rechazado). Termina uno antes de abrir otro: se llevan 2 a la vez como mucho.';
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'msg': tope}, 403)));
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('No puedes empezar otro conteo'), findsOneWidget);
      expect(find.text(tope), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing, reason: 'no es un problema de red');
    });
  });

  group('la portada de la herramienta', () {
    Map<String, dynamic> portada({required bool conAbiertos, String? tope}) => {
          'success': true,
          'puede': true,
          'yo': 3,
          'bloqueo': null,
          'tope': tope,
          'abiertos': conAbiertos
              ? [
                  {'id': 70, 'numero': 'Conteo #70', 'tienda': 'KIN-KIN MOTORS', 'por_empaque': false, 'lineas': 5, 'sin_cantidad': 0, 'sin_foto': 0, 'listos': 5, 'de_la_tienda': 2, 'guardado_hace': 'hace 5 min'},
                ]
              : [],
          'rechazados': [],
          'enviados': [],
          'grupos': [],
        };
    const tope = 'Ya tienes 2 conteos en «Contando»: #70 (KIN-KIN MOTORS) y #9 (GHMOIL, rechazado). Termina uno antes de abrir otro: se llevan 2 a la vez como mucho.';

    testWidgets('con el tope, «Empezar» apagado y el porqué; sin él, encendido', (tester) async {
      telefono(tester);
      var conTope = true;
      var abiertos = true;
      final api = Api(cliente: MockClient((r) async => respuestaJson(portada(conAbiertos: abiertos, tope: conTope ? tope : null))));
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Seguir contando'), findsOneWidget, reason: 'lo de la tienda sin agregar no deja terminar: no es «Seguir y terminar»');
      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('ci_empezar')), 200, scrollable: lista);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ci_tope')), findsOneWidget);
      expect(find.text('No puedes empezar otro conteo'), findsOneWidget);
      expect(find.text(tope), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('ci_empezar'))).onPressed, isNull);

      // Sin abiertos (los dos rechazados): la grande, también apagada.
      abiertos = false;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Empieza un conteo'), findsOneWidget);
      expect(find.text(tope), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('ci_empezar'))).onPressed, isNull);

      conTope = false;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ci_tope')), findsNothing);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('ci_empezar'))).onPressed, isNotNull);
    });
  });
}
