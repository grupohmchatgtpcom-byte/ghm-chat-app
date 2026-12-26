import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conteo.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:chat_ghm/pantallas/conteo_panel.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/ui/foto_producto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «Conteo de inventario» de Mi panel (app 0.9.8, 29 oct 2026), contra lo que arman `MiPanelAppController::conteosInicio`
// y `conteoContar`, `ConteoPanelController` (`App\Inventario\ConteoEnMiPanel`) y la captura web (`InventoryCountController`)
// por las rutas del token (`ConteoEnMiPanelAppTest` en el servidor).

const aceptarJson = {
  'clave': 'aceptar',
  'etiqueta': '👍 Aceptar el conteo',
  'estilo': 'principal',
  'pregunta': 'Tu observación: qué revisaste y si estás de acuerdo con lo contado',
  'obligatoria': true,
  'ayuda': 'Pasa a la revisión de Operaciones.',
  'pide_texto': true,
};

const rechazarTiendaJson = {'clave': 'rechazar_tienda', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'obligatoria': true, 'max': 1000, 'pide_texto': true};

Map<String, dynamic> continuarJson(int id) => {
      'clave': 'continuar',
      'etiqueta': '✏️ Continuar el conteo',
      'estilo': 'principal',
      'enlace': '/chat/mi-panel/conteos/contar/$id',
      'ayuda': 'Abre el conteo para seguir contando desde el teléfono.',
      'pide_texto': false,
    };

const finalizarJson = {'clave': 'finalizar', 'etiqueta': '🏁 Terminar el conteo', 'estilo': 'secundario', 'ayuda': 'Lo manda a la tienda.', 'pide_texto': false};

/// Una tarjeta de `ConteoEnMiPanel::tarjeta`.
Map<String, dynamic> tarjetaJson({
  int id = 53,
  String clave = 'pendiente_aprobacion',
  String texto = 'Por aceptar en la tienda',
  String color = 'info',
  int fase = 2,
  List<Map<String, dynamic>> acciones = const [aceptarJson, rechazarTiendaJson],
  bool esMio = false,
  bool porHacer = true,
  String detalle = '',
  String? lider = 'Luis Gómez',
}) =>
    {
      'id': id,
      'numero': 'Conteo #$id',
      'tienda': 'GHMOIL',
      'ubicacion_id': 4,
      'supervisor': 'Ana Pérez',
      'fecha': '28/10/2026 3:10 pm',
      'hace': 'hace 2 h',
      'fase': {'numero': fase, 'nombre': 'Revisión de la tienda', 'color': color},
      'estado': {'clave': clave, 'texto': texto, 'color': color, 'detalle': detalle},
      'productos': 3,
      'faltante_u': 2,
      'sobrante_u': 1.5,
      'monto_faltante': 20,
      'monto_sobrante': 4.5,
      'neta': -15.5,
      'por_contar': {'mas': 12, 'menos': 0},
      'lider': lider,
      'es_mio': esMio,
      'por_hacer': porHacer,
      'acciones': acciones,
      'link': '/inventory-counts/$id',
    };

/// `mi-panel/conteos/inicio`.
Map<String, dynamic> inicioJson({List<Map<String, dynamic>>? items, bool puedeCrear = true}) => {
      'ok': true,
      'titulo': 'Conteo de inventario',
      'vistas': [
        {'clave': 'contando', 'nombre': 'Contando', 'ayuda': 'Conteos abiertos o rechazados.'},
        {'clave': 'revision', 'nombre': 'Revisión de la tienda', 'ayuda': 'Esperan que el líder de tienda los revise.'},
        {'clave': 'operaciones', 'nombre': 'Revisión de Operaciones', 'ayuda': ''},
        {'clave': 'aprobacion', 'nombre': 'Aprobación', 'ayuda': ''},
        {'clave': 'por_ajustar', 'nombre': 'Por ajustar', 'ayuda': ''},
        {'clave': 'cerrados', 'nombre': 'Cerrados', 'ayuda': ''},
      ],
      'fases': [
        {'numero': 1, 'nombre': 'Conteo'},
        {'numero': 2, 'nombre': 'Revisión de la tienda'},
        {'numero': 3, 'nombre': 'Revisión de Operaciones'},
        {'numero': 4, 'nombre': 'Aprobación administrativa'},
        {'numero': 5, 'nombre': 'Ajuste de stock'},
      ],
      'vista_de_fase': {'1': 'contando', '2': 'revision', '3': 'operaciones', '4': 'aprobacion', '5': 'por_ajustar', '6': 'cerrados'},
      'puede_crear': puedeCrear,
      'vista': 'revision',
      'conteos': {'contando': 2, 'revision': 1, 'operaciones': 0, 'aprobacion': 0, 'por_ajustar': 0, 'cerrados': 7},
      'items': items ?? [tarjetaJson()],
      'mas': false,
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL'},
        {'id': 5, 'nombre': 'TECNOGHM'},
      ],
      'filtros': {'ubicacion': null, 'desde': null, 'hasta': null, 'q': ''},
    };

/// Una línea del detalle (`ConteoEnMiPanel::lineasDelDetalle`).
Map<String, dynamic> lineaJson({int id = 900, String producto = 'Aceite 20W50', double sistema = 5, double contado = 3, String caja = 'faltante', bool foto = true, String? imagen, double? stockVivo}) => {
      'id': id,
      'producto': producto,
      'imagen': imagen,
      'sku': 'AC-20',
      'unidad': 'Und',
      'sistema': sistema,
      if (stockVivo != null) 'stock_vivo': stockVivo,
      'contado_supervisor': contado,
      'diferencia_supervisor': contado - sistema,
      'contado': contado,
      'diferencia': contado - sistema,
      'corregida': false,
      'precio': 10,
      'monto': (contado - sistema).abs() * 10,
      'caja': caja,
      'puede_quitar': caja != 'exacto',
      'observacion': '',
      'obs_operaciones': '',
      'editado_por': null,
      'editado_at': null,
      'fotos': foto
          ? [
              {'path': 'inventory_count/${'a1B2' * 10}.jpg', 'url': 'https://web/x', 'thumb': 'https://web/x?thumb=1', 'fecha': '28/10/2026 3:00 pm'},
            ]
          : [],
    };

/// El detalle (`ConteoEnMiPanel::detalle`).
Map<String, dynamic> detalleJson({Map<String, dynamic>? item, List<Map<String, dynamic>>? lineas, bool editar = false, List<Map<String, dynamic>> libres = const []}) => {
      'success': true,
      ...(item ?? tarjetaJson()),
      'notas': 'Se contó el depósito',
      'lineas': lineas ?? [lineaJson(imagen: '/uploads/img/aceite.jpg'), lineaJson(id: 901, producto: 'Filtro de aire', sistema: 2, contado: 2, caja: 'exacto')],
      'totales': {
        'productos': 2,
        'faltante_u': 2,
        'sobrante_u': 0,
        'monto_faltante': 20,
        'monto_sobrante': 0,
        'neta': -20,
        'faltantes': 1,
        'sobrantes': 0,
        'exactos': 1,
        'supervisor_faltante_u': 2,
        'supervisor_sobrante_u': 0,
        'supervisor_monto_faltante': 20,
        'supervisor_monto_sobrante': 0,
        'supervisor_neta': -20,
        'deuda': 20,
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
      'historial': [
        {'que': 'Conteo abierto', 'quien': 'Ana Pérez', 'cuando': '28/10/2026 1:00 pm', 'nota': 'Se contó el depósito'},
        {'que': 'Terminado', 'quien': '', 'cuando': '28/10/2026 3:00 pm', 'nota': ''},
      ],
      'puede_editar_cantidad': editar,
      'exactos_libres': libres,
      'pdf': '/formatos/conteo/53/pdf',
      'pdfs': [
        {'parte': 'diferencias', 'etiqueta': 'PDF Diferencias', 'url': '/formatos/conteo/53/pdf?parte=diferencias', 'archivo': 'CONTEO-53-diferencias.pdf'},
      ],
      'csv': {'url': '/chat/mi-panel/conteos/53?formato=csv', 'archivo': 'reporte_conteo_53.csv'},
      'puede_eliminar': false,
      'sin_lider': false,
      'aviso_lider': null,
    };

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  test('las cuentas y las direcciones del conteo, como la web', () {
    expect(cantConteo(1234.5), '1.234,5');
    expect(cantConteo(-3), '−3');
    expect(cantConteo(2.00001), '2');
    expect(dineroConteo(1234.5), '\$1.234,50');
    expect(dineroConteo(-15.5), '−\$15,50');
    expect(leerCantidadConteo('2,5'), 2.5);
    expect(leerCantidadConteo('1.234,5'), 1234.5);
    expect(leerCantidadConteo('3.5'), 3.5);
    expect(leerCantidadConteo(''), isNull);
    expect(leerCantidadConteo('-2')!.isNaN, isTrue);
    expect(cantidadParaEscribir(4.5), '4,5');
    expect(cantidadParaEscribir(4), '4');
    expect(urlDeLaAppConteo('/formatos/conteo/53/pdf?parte=diferencias'), endsWith('/api/chat/v1/formatos/conteo/53/pdf?parte=diferencias'));
    expect(urlDeLaAppConteo('/chat/mi-panel/conteos/53?formato=csv'), endsWith('/api/chat/v1/mi-panel/conteos/53?formato=csv'));
    expect(urlDeLaAppConteo('/stock-adjustments/9'), isNull, reason: 'lo demás se abre en el sistema');
    expect(urlFotoConteo('inventory_count/x.jpg', miniatura: true), endsWith('/api/chat/v1/inventory-counts/photo?p=inventory_count%2Fx.jpg&thumb=1'));
    expect(conteoDelEnlace('/chat/mi-panel/conteos/contar/53'), 53);
    // El botón de la tarjeta: devolver, rechazar y descartar no lo son, ni los del analista sobre el conteo de otro.
    expect(pasoDeLaTarjeta(tarjetaJson())!['clave'], 'aceptar');
    expect(pasoDeLaTarjeta(tarjetaJson(acciones: const [rechazarTiendaJson])), isNull);
    expect(pasoDeLaTarjeta(tarjetaJson(acciones: [continuarJson(53), finalizarJson])), isNull, reason: 'el conteo de otro analista');
    expect(pasoDeLaTarjeta(tarjetaJson(esMio: true, acciones: [continuarJson(53), finalizarJson]))!['clave'], 'continuar');
    final m = leerMotivoConteo('DEVUELTO A OPERACIONES 28/10/2026 10:05 por Henry: revisen el aceite');
    expect((m.titulo, m.quien, m.cuando, m.nota), ('Devuelto a Operaciones', 'Henry', '28/10/2026 10:05', 'revisen el aceite'));
  });

  testWidgets('Mi panel: el botón del conteo con su número, y abre su pantalla', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'datos': {
            'secciones': {'metas': false, 'pedidos': false, 'conteo': true},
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
          'inventario_por_hacer': {'conteo': 2},
        });
      }
      return respuestaJson(inicioJson());
    }));
    final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
        'permisos': {},
        'herramientas_propias': [],
      });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Conteo de inventario'), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: 'lo que espera un paso suyo');

    await tester.tap(find.text('Conteo de inventario'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/conteos/inicio'));
    expect(pedidas.last.url.queryParameters.containsKey('vista'), isFalse, reason: 'sin pestaña: abre la que le toca');
    expect(find.text('Conteo #53'), findsOneWidget);
  });

  testWidgets('la lista: las fases con su número, la tarjeta, cambiar de fase, filtrar y buscar', (tester) async {
    telefono(tester);
    final semantica = tester.ensureSemantics();
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      return respuestaJson({'success': true, ...inicioJson(items: const []), 'vista': r.url.queryParameters['vista'] ?? 'revision'}..remove('vistas'));
    }));
    await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byKey(const ValueKey('fase_cerrados')), matching: find.text('7')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('fase_cerrados')), matching: find.text('Cerrados')), findsOneWidget);
    expect(find.bySemanticsLabel('Revisión de la tienda: 1 conteo, te toca 1'), findsOneWidget,
        reason: 'un servidor sin `por_hacer`: la fase que se mira marca lo suyo por sus tarjetas');
    expect(find.bySemanticsLabel('Contando: 2 conteos'), findsOneWidget);
    expect(find.text('Esperan que el líder de tienda los revise.'), findsOneWidget, reason: 'la ayuda de la pestaña');
    expect(find.text('GHMOIL'), findsOneWidget);
    expect(find.text('Contó Ana Pérez · Líder: Luis Gómez · 28/10/2026 3:10 pm'), findsOneWidget);
    expect(find.text('Por aceptar en la tienda'), findsOneWidget);
    expect(find.text('Te toca'), findsOneWidget);
    expect(find.text('−\$15,50'), findsOneWidget, reason: 'la neta: falta más de lo que sobra');
    expect(find.widgetWithText(FilledButton, '👍 Aceptar el conteo'), findsOneWidget);
    expect(find.text('Nuevo conteo'), findsOneWidget, reason: 'puede contar');

    await tester.tap(find.byKey(const ValueKey('fase_contando')));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/conteos/datos'));
    expect(pedidas.last.url.queryParameters['vista'], 'contando');
    expect(find.text('Ningún conteo abierto'), findsOneWidget);
    expect(find.text('Ver «Revisión de la tienda» (1)'), findsOneWidget, reason: 'dice dónde hay algo');

    await tester.tap(find.text('Cualquier fecha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hoy'));
    await tester.pumpAndSettle();
    expect(find.text('Hoy'), findsOneWidget, reason: 'el botón de las fechas dice cuáles se eligieron');
    final hoy = DateTime.now();
    final iso = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}-${hoy.day.toString().padLeft(2, '0')}';
    expect(pedidas.last.url.queryParameters['desde'], iso);
    expect(pedidas.last.url.queryParameters['hasta'], iso);
    expect(find.text('Nada con estos filtros'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '#53');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters['q'], '#53');
    expect(pedidas.last.url.queryParameters['vista'], 'contando');
    await tester.tap(find.byTooltip('Quitar los filtros'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters.containsKey('desde'), isFalse, reason: 'la × quita los filtros');
    expect(pedidas.last.url.queryParameters['q'], '#53', reason: 'y deja lo escrito');
    expect(find.byTooltip('Quitar los filtros'), findsNothing);
    await tester.tap(find.text('Quitar la búsqueda'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters.containsKey('q'), isFalse);
    semantica.dispose();
  });

  testWidgets('las seis fases se ven a la vez en un teléfono chico, con letra grande, y «te toca» marca la que espera algo', (tester) async {
    // 360 × 800 dp, el teléfono más chico que se usa, con la letra del sistema al 130 %.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final semantica = tester.ensureSemantics();
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          ...inicioJson(),
          'vista': r.url.queryParameters['vista'] ?? 'revision',
          'conteos': {'contando': 25, 'revision': 10, 'operaciones': 0, 'aprobacion': 12, 'por_ajustar': 3, 'cerrados': 1234},
          'por_hacer': {'contando': 0, 'revision': 0, 'operaciones': 0, 'aprobacion': 3, 'por_ajustar': 1, 'cerrados': 0},
          'ubicaciones': [
            {'id': 4, 'nombre': 'EL REY AUTO MOTORS, VI C.A. (SUCURSAL CENTRO)'},
            {'id': 5, 'nombre': 'TECNOGHM'},
          ],
        })));
    await tester.pumpWidget(MaterialApp(
      builder: (context, hijo) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: hijo!),
      home: ConteoPantalla(api: api),
    ));
    await tester.pumpAndSettle();

    for (final clave in ['contando', 'revision', 'operaciones', 'aprobacion', 'por_ajustar', 'cerrados']) {
      final caja = tester.getRect(find.byKey(ValueKey('fase_$clave')));
      expect(caja.left >= 0 && caja.right <= 360, isTrue, reason: '«$clave» se ve sin deslizar ($caja)');
    }
    expect(find.descendant(of: find.byKey(const ValueKey('fase_aprobacion')), matching: find.text('3')), findsOneWidget,
        reason: 'lo que le toca, en una fase que no se está mirando');
    expect(find.bySemanticsLabel('Aprobación: 12 conteos, te tocan 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Por ajustar: 3 conteos, te toca 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Revisión de la tienda: 10 conteos'), findsOneWidget, reason: 'donde no le toca nada, sin insignia');
    expect(find.descendant(of: find.byKey(const ValueKey('fase_cerrados')), matching: find.text('1234')), findsOneWidget);
    expect(tester.getRect(find.byIcon(Icons.event_outlined)).right, lessThanOrEqualTo(360), reason: 'los filtros caben en una fila');

    await tester.tap(find.byKey(const ValueKey('fase_aprobacion')));
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Aprobación: 12 conteos, te tocan 3')).properties.selected, isTrue);
    semantica.dispose();
  });

  testWidgets('el botón de la tarjeta abre la hoja con el cuadro del paso; hecho, se repinta y la lista se pone al día', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final aceptado = tarjetaJson(clave: 'aceptado', texto: 'Aceptado por la tienda: por revisar de Operaciones', color: 'teal', fase: 3, acciones: const [], porHacer: false);
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') return respuestaJson({'success': true, 'msg': 'Conteo aceptado.', 'detalle': detalleJson(item: aceptado)});
      if (r.url.path.endsWith('/mi-panel/conteos/53')) return respuestaJson(detalleJson());
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      return respuestaJson({'success': true, ...inicioJson(items: [aceptado])}..remove('vistas'));
    }));
    await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
    await tester.pumpAndSettle();

    final btnAceptar = find.widgetWithText(FilledButton, '👍 Aceptar el conteo');
    await tester.ensureVisible(btnAceptar);
    await tester.pumpAndSettle();
    await tester.tap(btnAceptar);
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/conteos/53'));
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'el paso de la tarjeta abre su cuadro en cuanto llega el detalle');
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Todo cuadra');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/mi-panel/conteos/53/accion'));
    expect(envio.bodyFields, {'accion': 'aceptar', 'nota': 'Todo cuadra'});
    expect(find.text('Conteo aceptado.'), findsOneWidget);
    expect(find.text('Aceptado por la tienda: por revisar de Operaciones'), findsOneWidget, reason: 'la hoja se repinta con el detalle que devuelve');
    expect(pedidas.where((r) => r.url.path.endsWith('/conteos/datos')), hasLength(1), reason: 'la lista de detrás se pone al día');
  });

  testWidgets('la hoja: las cajas, lo que ha pasado, el reporte y corregir una línea con el lápiz y añadir a una caja', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final revisar = tarjetaJson(clave: 'informado', texto: 'Por revisar de Operaciones', color: 'teal', fase: 3, acciones: const [
      {'clave': 'analizar', 'etiqueta': '🔎 Revisar y enviar a aprobación', 'estilo': 'principal', 'pregunta': 'Análisis', 'obligatoria': true, 'max': 5000, 'borrador': '', 'pide_texto': true},
    ]);
    final libre = {'id': 901, 'producto': 'Filtro de aire', 'sku': 'FA-1', 'sistema': 2};
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') return respuestaJson({'success': true, 'msg': 'Cantidad corregida.', 'detalle': detalleJson(item: revisar, editar: true, libres: [libre])});
      return respuestaJson(detalleJson(item: revisar, editar: true, libres: [libre]));
    }));
    await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
    await tester.pumpAndSettle();

    expect(find.text('Conteo #53'), findsOneWidget);
    expect(find.text('🔎 Revisar y enviar a aprobación'), findsOneWidget, reason: 'el paso, en el pie');
    // La hoja es una lista que construye lo que se ve: se baja hasta cada bloque.
    final hoja = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Lo que ha pasado'), 250, scrollable: hoja);
    expect(find.text('Lo que ha pasado'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Faltantes · 1'), 250, scrollable: hoja);
    expect(find.text('Falta 2'), findsWidgets);
    expect(find.byWidgetPredicate((w) => w is FotoProducto && w.ruta == '/uploads/img/aceite.jpg' && w.nombre == 'Aceite 20W50'), findsWidgets,
        reason: 'la foto del producto, al lado del nombre');
    await tester.scrollUntilVisible(find.text('Sobrantes · 0'), 250, scrollable: hoja);
    expect(find.text('Sobrantes · 0'), findsOneWidget);

    await tester.ensureVisible(find.text('✏️ Corregir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('✏️ Corregir'));
    await tester.pumpAndSettle();
    expect(find.text('Corregir la cantidad'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Existencia física real en tienda (Und)'), '4,5');
    await tester.pump();
    expect(find.text('Queda: falta 0,5 · \$5,00 · Stock quedará en 4,5'), findsOneWidget, reason: 'cómo queda, antes de guardar');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar la corrección'));
    await tester.pump();
    expect(find.text('Escribe la observación de Operaciones.'), findsOneWidget, reason: 'la observación es obligatoria');
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
    await tester.enterText(find.widgetWithText(TextField, 'Observación de Operaciones'), 'Recontado');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar la corrección'));
    await tester.pumpAndSettle();
    final corregir = pedidas.lastWhere((r) => r.method == 'POST');
    expect(corregir.url.path, endsWith('/mi-panel/conteos/53/lineas/900'));
    expect(corregir.bodyFields, {'counted_qty': '4.5', 'obs_operaciones': 'Recontado'}, reason: 'con punto decimal: es un número que se guarda');
    expect(find.text('Cantidad corregida.'), findsOneWidget);

    // Añadir a Faltantes: solo uno exacto, y menos que el sistema (lo dice antes de mandar nada).
    await tester.ensureVisible(find.text('＋ Añadir a Faltantes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('＋ Añadir a Faltantes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filtro de aire').last);
    await tester.pumpAndSettle();
    expect(find.text('Añadir a Faltantes'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Existencia física real en tienda (Und)'), '3');
    await tester.pump();
    expect(find.text('En Faltantes lo contado tiene que ser MENOR que el sistema (2). Si hay más, añádelo en Sobrantes.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Existencia física real en tienda (Und)'), '1');
    await tester.enterText(find.widgetWithText(TextField, 'Observación de Operaciones'), 'Faltaba uno');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar en Faltantes'));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((r) => r.method == 'POST').bodyFields, {'counted_qty': '1.0', 'obs_operaciones': 'Faltaba uno', 'caja': 'faltante'});
    expect(find.text('Añadido a Faltantes.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('terminar desde la hoja con un producto sin foto no manda nada: dice cuál y lleva a contar', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final abierto = tarjetaJson(clave: 'abierto', texto: 'Abierto: contando', color: 'default', fase: 1, esMio: true, acciones: [continuarJson(53), finalizarJson]);
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      return respuestaJson(detalleJson(item: abierto, lineas: [lineaJson(foto: false)]));
    }));
    await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('🏁 Terminar el conteo'));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no se puede terminar'), findsOneWidget);
    expect(find.text('Un producto no tiene foto. Tómasela en la pantalla de contar.'), findsOneWidget);
    expect(find.text('• Aceite 20W50'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
  });

  testWidgets('detalle del conteo tiene buscador instantáneo (SKU, marca, nota, usuario), filtros rápidos y buscador en cajas', (tester) async {
    telefono(tester);
    final lineas = <Map<String, dynamic>>[
      {...lineaJson(id: 1, producto: 'Aceite 20W50 Mineral', sistema: 10, contado: 8, caja: 'faltante', foto: true), 'sku': 'AC-2050', 'marca': 'Voltex', 'observacion': 'Falta envase roto'},
      {...lineaJson(id: 2, producto: 'Filtro de Aceite', sistema: 5, contado: 5, caja: 'exacto', foto: false), 'sku': 'FL-100', 'marca': 'Ferca', 'observacion': ''},
      {...lineaJson(id: 3, producto: 'Bujía Iridium', sistema: 4, contado: 6, caja: 'sobrante', foto: true), 'sku': 'BJ-300', 'marca': 'NGK', 'observacion': 'Caja adicional'},
      {...lineaJson(id: 4, producto: 'Correa Tiempo', sistema: 6, contado: 4, caja: 'faltante', foto: false), 'sku': 'CR-400', 'marca': 'Gates', 'observacion': ''},
      {...lineaJson(id: 5, producto: 'Pastilla de Freno', sistema: 8, contado: 7, caja: 'faltante', foto: false), 'sku': 'PF-500', 'marca': 'Brembo', 'observacion': ''},
      {...lineaJson(id: 6, producto: 'Liga de Freno DOT4', sistema: 9, contado: 8, caja: 'faltante', foto: false), 'sku': 'LF-600', 'marca': 'ACDelco', 'observacion': 'Revisó José'},
    ];
    final api = Api(cliente: MockClient((_) async => respuestaJson(detalleJson(lineas: lineas))));
    await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
    await tester.pumpAndSettle();

    final hoja = find.byType(Scrollable).first;
    // Caja Faltantes con 4+ productos muestra su propio buscador instantáneo.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_buscar_caja_faltante')), 250, scrollable: hoja);
    await tester.enterText(find.byKey(const ValueKey('cn_buscar_caja_faltante')), 'brembo');
    await tester.pumpAndSettle();
    expect(find.text('1 de 4'), findsOneWidget);
    expect(find.text('Pastilla de Freno'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('cn_buscar_caja_faltante')), '');
    await tester.pumpAndSettle();

    // Productos contados: buscador + 6 filtros rápidos.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_buscar_contados')), 250, scrollable: hoja);
    expect(find.byKey(const ValueKey('cn_filtro_todos')), findsOneWidget);
    expect(find.byKey(const ValueKey('cn_filtro_dif')), findsOneWidget);
    expect(find.byKey(const ValueKey('cn_filtro_exacto')), findsOneWidget);
    expect(find.byKey(const ValueKey('cn_filtro_faltante')), findsOneWidget);
    expect(find.byKey(const ValueKey('cn_filtro_sobrante')), findsOneWidget);
    expect(find.byKey(const ValueKey('cn_filtro_foto')), findsOneWidget);

    // Filtrar por Sobrantes -> solo Bujía Iridium (1 de 6).
    final chipSobrante = find.byKey(const ValueKey('cn_filtro_sobrante'));
    await tester.ensureVisible(chipSobrante);
    await tester.pumpAndSettle();
    await tester.tap(chipSobrante);
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 1 de 6'), findsOneWidget);
    expect(find.text('Bujía Iridium'), findsWidgets);

    // Buscar por observación sin tilde ("reviso jose") tras volver a Todos.
    final chipTodos = find.byKey(const ValueKey('cn_filtro_todos'));
    await tester.ensureVisible(chipTodos);
    await tester.pumpAndSettle();
    await tester.tap(chipTodos);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('cn_buscar_contados')), 'reviso jose');
    await tester.pumpAndSettle();
    expect(find.text('Mostrando 1 de 6'), findsOneWidget);
    expect(find.text('Liga de Freno DOT4'), findsWidgets);

    // Búsqueda sin coincidencias muestra «Restablecer filtros».
    await tester.enterText(find.byKey(const ValueKey('cn_buscar_contados')), 'inexistente-xyz');
    await tester.pumpAndSettle();
    final btnReset = find.byKey(const ValueKey('cn_reset_contados'));
    await tester.ensureVisible(btnReset);
    await tester.pumpAndSettle();
    await tester.tap(btnReset);
    await tester.pumpAndSettle();
    expect(find.text('lo que contó el analista'), findsOneWidget);
  });

  group('contar en el teléfono', () {
    Map<String, dynamic> contarJson({Map<String, dynamic>? conteo, String? bloqueo}) => {
          'success': true,
          'puede_crear': true,
          'motivo': null,
          'conteo': conteo,
          'ubicaciones': [
            {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
          ],
          'titulo': conteo == null ? 'Nuevo conteo' : 'Conteo #${conteo['id']}',
          'bloqueo': bloqueo,
        };
    final producto = {'product_id': 77, 'variation_id': 501, 'name': 'Aceite 20W50', 'sku': 'AC-20', 'unit': 'Und', 'marca': 'Shell', 'categoria': 'Aceites', 'qty_available': 5, 'sell_price': 10};

    test('el conteo nuevo nace con su marca, el reintento la lleva igual y luego sigue con su número', () async {
      final guardados = <Map<String, dynamic>>[];
      var falla = true;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(contarJson());
        if (r.url.path.endsWith('/mi-panel/conteos/datos')) return respuestaJson({'success': true, 'items': []});
        if (r.url.path.endsWith('/inventory-counts')) {
          guardados.add(jsonDecode(r.body) as Map<String, dynamic>);
          if (falla) {
            falla = false;
            throw http.ClientException('sin señal');
          }
          return respuestaJson({'success': true, 'inventory_count_id': 61, 'saved_at': '10:00:00 AM', 'total_lines': 1});
        }
        return respuestaJson({'success': false});
      }));
      final local = AlmacenEnMemoria();
      final e = ConteoContarEstado(api: api, local: local, miId: 3);
      await e.abrir();
      expect(e.etapa, EtapaContar.tienda);
      expect(e.ubicaciones.single['tienda'], 'GHMOIL');
      e.empezarEn(e.ubicaciones.single);
      e.agregar(LineaConteo.deProducto(producto, 3)..fotos.add(const FotoConteo('inventory_count/f.jpg', '28/10 3:00 pm')));
      expect(await e.guardarYa(), isFalse, reason: 'sin señal');
      expect(e.errorGuardar!.sinRed, isTrue);
      expect(e.sucio, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(local.datos['u3_conteo_nuevo'], contains('Aceite 20W50'), reason: 'lo contado queda en el teléfono');

      expect(await e.reintentar(), isTrue);
      expect(guardados, hasLength(2));
      expect(guardados[0]['client_token'], isNotEmpty);
      expect(guardados[1]['client_token'], guardados[0]['client_token'], reason: 'el reintento sigue el conteo que ya nació');
      expect(guardados[1]['inventory_count_id'], isNull);
      expect(guardados[1]['cantidad_en_blanco'], 1, reason: 'el blanco es «sin contar» y el 0 «no hay ninguno» (e33a4435)');
      expect(guardados[1]['location_id'], 4);
      expect(guardados[1]['lines'], [
        {'product_id': 77, 'variation_id': 501, 'system_qty_snapshot': 5.0, 'counted_qty': 3.0, 'observacion': '', 'fotos': ['inventory_count/f.jpg']},
      ]);
      expect(e.id, 61);
      expect(e.sucio, isFalse);
      expect(local.datos['u3_conteo_nuevo'], '', reason: 'ya está en el sistema');

      e.poner(e.lineas.single, 4);
      expect(await e.guardarYa(), isTrue);
      expect(guardados.last['inventory_count_id'], 61);
      expect(guardados.last.containsKey('client_token'), isFalse, reason: 'con número ya no hace falta');
      e.dispose();
    });

    test('un conteo que ya no está abierto deja de guardar; con un cierre pendiente, se bloquea', () async {
      var respuesta = respuestaJson({'success': false, 'msg': 'No se encontró el conteo #61 abierto: ya se terminó o cambió de paso en otro sitio.'});
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar/61')) {
          return respuestaJson(contarJson(conteo: {
            'id': 61,
            'numero': 'Conteo #61',
            'ubicacion_id': 4,
            'tienda': 'GHMOIL',
            'cuenta_por_empaque': false,
            'notas': '',
            'supervisor': 'Ana Pérez',
            'es_mio': true,
            'lineas': [
              {'product_id': 77, 'variation_id': 501, 'system_qty_snapshot': 5, 'counted_qty': 3, 'observacion': '', 'fotos': [], 'nombre': 'Aceite 20W50', 'sku': 'AC-20', 'unidad': 'Und', 'precio': 10, 'miniaturas': []},
            ],
          }));
        }
        return respuesta;
      }));
      final e = ConteoContarEstado(api: api, id: 61);
      await e.abrir();
      expect(e.etapa, EtapaContar.contando);
      expect(e.lineas.single.nombre, 'Aceite 20W50');
      expect(e.sucio, isFalse, reason: 'lo del servidor no se vuelve a guardar');
      e.poner(e.lineas.single, 4);
      await e.guardarYa();
      expect(e.etapa, EtapaContar.cerrado);
      expect(e.msgCerrado, startsWith('No se encontró el conteo #61 abierto'));

      respuesta = respuestaJson({'success': false, 'msg': 'Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.'}, 423);
      final b = ConteoContarEstado(api: api, id: 61);
      await b.abrir();
      b.poner(b.lineas.single, 4);
      await b.guardarYa();
      expect(b.etapa, EtapaContar.bloqueado);
      expect(b.msgBloqueo, 'Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.');
      e.dispose();
      b.dispose();
    });

    test('terminar: con un producto en BLANCO no manda nada; el 0 sí vale («no hay ninguno»), y termina con el paso de Mi panel', () async {
      final posts = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') posts.add(r);
        if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(contarJson());
        if (r.url.path.endsWith('/inventory-counts')) return respuestaJson({'success': true, 'inventory_count_id': 62});
        if (r.url.path.endsWith('/mi-panel/conteos/62/accion')) return respuestaJson({'success': true, 'msg': 'Conteo enviado a 1 usuario(s) de la ubicación para su aceptación.', 'detalle': detalleJson()});
        return respuestaJson({'success': true, 'items': []});
      }));
      final e = ConteoContarEstado(api: api);
      await e.abrir();
      e.empezarEn(e.ubicaciones.single);
      final l = e.agregar(LineaConteo.deProducto(producto, null)).linea;
      expect(l.contado, isNull, reason: 'elegido de la lista: en blanco');
      expect(await e.guardarYa(), isTrue);
      final guardado = jsonDecode(posts.last.body) as Map<String, dynamic>;
      expect(((guardado['lines'] as List).single as Map)['counted_qty'], isNull, reason: 'en blanco va null: sin contar');
      expect(guardado['cantidad_en_blanco'], 1);
      expect(await e.terminar(), ConteoContarEstado.textoAntesDeTerminar);
      expect(posts.where((r) => r.url.path.endsWith('/accion')), isEmpty);

      e.cambiar(l, -1);
      expect(l.contado, 0, reason: '«−» desde el blanco deja 0');
      e.agregarFoto(l, const FotoConteo('inventory_count/f.jpg'));
      expect(await e.terminar(), isNull, reason: 'el 0 vale: no hay ninguno');
      expect(e.etapa, EtapaContar.terminado);
      expect(e.msgFin, startsWith('Conteo enviado'));
      final fin = posts.last;
      expect(fin.url.path, endsWith('/mi-panel/conteos/62/accion'));
      expect(fin.bodyFields, {'accion': 'finalizar', 'nota': ''});
      final ultimo = jsonDecode(posts.lastWhere((r) => r.url.path.endsWith('/inventory-counts')).body) as Map<String, dynamic>;
      expect(((ultimo['lines'] as List).single as Map)['counted_qty'], 0.0, reason: 'el 0 se guarda como 0');
      expect(e.resumenFin!.faltantes, 1, reason: 'había 5 y no hay ninguno: faltan 5');
      expect(e.resumenFin!.faltanU, 5);
      e.dispose();
    });

    test('lo escaneado nace en 1, y sumar a una línea en blanco empieza en 0', () {
      final e = ConteoContarEstado(api: Api());
      final enBlanco = e.agregar(LineaConteo.deProducto(producto, null)).linea;
      expect(enBlanco.contado, isNull);
      expect(enBlanco.diferencia, 0, reason: 'sin contar no tiene diferencia todavía');
      expect(e.resumen().faltantes, 0, reason: 'ni falta ni sobra todavía');
      final r = e.agregar(LineaConteo.deProducto(producto, 1));
      expect(r.yaEstaba, isTrue);
      expect(r.linea.contado, 1, reason: 'escaneado otra vez: 0 + 1');
      e.poner(r.linea, null);
      expect(r.linea.contado, isNull, reason: 'vaciar la cantidad la deja en blanco');
      expect(cantConteo(null), '—');
      expect(cantidadParaEscribir(null), '');
      e.dispose();
    });

    test('las fotos de los productos: la de la línea, o la que se pide aparte para la lista de la tienda', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/mi-panel/conteos/imagenes')) {
          return respuestaJson({'ok': true, 'imagenes': {'501': '/uploads/img/aceite.jpg'}});
        }
        return respuestaJson({'success': true});
      }));
      final e = ConteoContarEstado(api: api);
      expect(LineaConteo.deServidor({'variation_id': 7, 'imagen': '/uploads/img/x.jpg'}).imagen, '/uploads/img/x.jpg');
      expect(LineaConteo.deBorrador(LineaConteo.deServidor({'variation_id': 7, 'imagen': '/uploads/img/x.jpg'}).aBorrador()).imagen, '/uploads/img/x.jpg',
          reason: 'el borrador la conserva');

      await e.traerImagenes([501, 502, 501]);
      expect(pedidas.single.url.queryParameters['v'], '501,502');
      expect(e.imagenDe(501), '/uploads/img/aceite.jpg');
      expect(e.imagenDe(502), '', reason: 'sin foto');
      expect(e.imagenDe(502, '/uploads/img/propia.jpg'), '/uploads/img/propia.jpg', reason: 'la de la línea manda');
      await e.traerImagenes([501, 502]);
      expect(pedidas, hasLength(1), reason: 'lo ya pedido no se vuelve a pedir');
      e.dispose();
    });

    testWidgets('la pantalla: elegir la tienda, buscar un producto, ponerle cuántos y la foto obligatoria', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(contarJson());
        if (r.url.path.endsWith('/mi-panel/conteos/datos')) return respuestaJson({'success': true, 'items': []});
        if (r.url.path.endsWith('/inventory-counts/stock-products')) return respuestaJson({'results': [producto]});
        return respuestaJson({'success': true, 'inventory_count_id': 63});
      }));
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo conteo'), findsOneWidget);
      expect(find.text('Elige dónde vas a contar'), findsOneWidget);
      await tester.tap(find.text('GHMOIL (BL0004)'));
      await tester.pumpAndSettle();
      expect(find.text('Vas a contar en GHMOIL'), findsOneWidget);
      expect(find.text('Empieza a contar'), findsOneWidget);

      await tester.tap(find.text('Buscar o escribir el código'));
      await tester.pumpAndSettle();
      final lista = pedidas.lastWhere((r) => r.url.path.endsWith('/stock-products'));
      expect(jsonDecode(lista.body), {'location_id': 4, 'term': '', 'exclude': []});
      await tester.tap(find.text('Aceite 20W50'));
      await tester.pumpAndSettle();
      expect(find.text('Agregar al conteo'), findsOneWidget);
      expect(find.text('Sistema: 5 Und'), findsOneWidget);
      expect(find.text('Sin contar: pon cuántos hay (0 si no hay ninguno).'), findsOneWidget, reason: 'elegido de la lista: en blanco');
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      expect(find.text('Pon cuántos hay (0 si no hay ninguno).'), findsOneWidget, reason: 'en blanco no se agrega');
      await tester.tap(find.text('+'));
      await tester.pump();
      expect(find.text('Faltan 4 frente al sistema.'), findsOneWidget, reason: '«+» desde el blanco deja 1');
      await tester.tap(find.text('−'));
      await tester.tap(find.text('−'));
      await tester.pump();
      expect(find.text('Faltan 5 frente al sistema.'), findsOneWidget, reason: 'el 0 vale: no hay ninguno');

      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Falta la foto del producto: tómala para agregarlo.'), findsOneWidget, reason: 'sin foto no se agrega');
      expect(pedidas.where((r) => r.url.path.endsWith('/inventory-counts')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stock_vivo y sistema negativo: muestra hoy Y, calcula stock final efectivo y alerta con botón Poner 0 físico', (tester) async {
      telefono(tester);
      final enOps = tarjetaJson(clave: 'aceptado', texto: 'Por revisar en Operaciones', color: 'teal', fase: 3, acciones: const []);
      final det = detalleJson(
        item: enOps,
        editar: true,
        lineas: [
          lineaJson(
            id: 950,
            producto: 'Bujía Iridium',
            sistema: -2,
            contado: 2,
            caja: 'sobrante',
            stockVivo: 0,
          ),
        ],
      );
      final api = Api(cliente: MockClient((r) async => respuestaJson(det)));
      await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 53)));
      await tester.pumpAndSettle();

      // Bajar en la lista perezosa hasta la caja de Sobrantes donde está Bujía Iridium
      final hoja = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Bujía Iridium'), 250, scrollable: hoja);
      await tester.pumpAndSettle();

      // La fila en Sobrantes muestra Sistema −2 · hoy 0
      expect(find.textContaining('Sistema −2 · hoy 0', findRichText: true), findsOneWidget);

      await tester.ensureVisible(find.text('✏️ Corregir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('✏️ Corregir'));
      await tester.pumpAndSettle();

      // En _EditorLinea: sis=-2, vivo=0, v=2 => dif=4, yaRep=min(2, 2)=2 => difEf=2 => stockFinal=2
      expect(find.textContaining('Stock quedará en 2'), findsWidgets);
      expect(find.byKey(const ValueKey('cn_editor_alerta_negativo')), findsOneWidget);
      expect(find.byKey(const ValueKey('cn_editor_poner_cero')), findsOneWidget);

      // Tocar el botón rápido «Poner 0 físico (dejar stock en 0)» pone 0 y actualiza la vista previa
      await tester.tap(find.byKey(const ValueKey('cn_editor_poner_cero')));
      await tester.pump();
      expect(find.byKey(const ValueKey('cn_editor_alerta_negativo')), findsNothing);
      // Con v=0, sis=-2, vivo=0 => dif=2, yaRep=2 => difEf=0 => stockFinal=0
      expect(find.textContaining('Stock quedará en 0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
