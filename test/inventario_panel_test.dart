import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/inventario_panel.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/ui/ficha_inventario.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «Carga de compra» y «Descarga de inventario» de Mi panel (27 oct 2026), contra lo que arman
// `MiPanelAppController::inventarioInicio` y `InventarioPanelController` (`App\Inventario\EnMiPanel`).

const verificarJson = {
  'clave': 'verificar',
  'etiqueta': '📋 Verificar',
  'estilo': 'principal',
  'pregunta': 'Qué revisaste y por qué procede la descarga',
  'obligatoria': true,
  'pide_texto': true,
};

const rechazarJson = {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'obligatoria': true, 'pide_texto': true};

/// Una tarjeta de `EnMiPanel::tarjeta` (una descarga solicitada, con los pasos de Operaciones).
Map<String, dynamic> itemJson({int id = 31, List<Map<String, dynamic>> acciones = const [verificarJson, rechazarJson], String estado = 'Solicitada', String color = 'info'}) => {
      'id': id,
      'numero': 'Descarga #$id',
      'tienda': 'GHMOIL',
      'contraparte_et': 'Motivo',
      'contraparte': 'Producto dañado en el almacén',
      'documento_et': 'Ajuste de stock',
      'documento': '',
      'compra': '',
      'solicitante': 'Ana Pérez',
      'estado': estado,
      'estado_clave': estado == 'Verificada' ? 'verificada' : 'solicitada',
      'estado_color': color,
      'estado_detalle': '',
      'presidencia': '',
      'presidencia_hecho': false,
      'productos': 2,
      'unidades': '5',
      'fecha': '27/10/2026 1:30 pm',
      'hace': 'hace 3 h',
      'acciones': acciones,
      'link': '/descargas/$id',
    };

/// `mi-panel/inventario/descarga/inicio`: el título, las pestañas en lista y la primera página.
Map<String, dynamic> inicioJson({List<Map<String, dynamic>>? items}) => {
      'ok': true,
      'tipo': 'descarga',
      'titulo': 'Descarga de inventario',
      'vistas': [
        {'clave': 'por_hacer', 'nombre': 'Por hacer'},
        {'clave': 'en_curso', 'nombre': 'En curso'},
        {'clave': 'procesadas', 'nombre': 'Procesadas'},
        {'clave': 'cerradas', 'nombre': 'Rechazadas'},
      ],
      'vista': 'por_hacer',
      'conteos': {'por_hacer': 1, 'en_curso': 2, 'procesadas': 7, 'cerradas': 0},
      'items': items ?? [itemJson()],
      'mas': false,
    };

/// El detalle (`EnMiPanel::detalle`): la tarjeta, sus productos, la nota y lo que ha pasado.
Map<String, dynamic> detalleJson({Map<String, dynamic>? item, List<Map<String, dynamic>>? historial}) => {
      'success': true,
      ...(item ?? itemJson()),
      'lineas': [
        {'producto': 'Aceite 20W50', 'sku': 'AC-20', 'cantidad': '3'},
        {'producto': 'Filtro de aire', 'sku': '', 'cantidad': '2'},
      ],
      'nota': 'Se mojaron con la lluvia',
      'historial': historial ?? [
        {'que': 'Solicitud de descarga creada', 'quien': 'Ana Pérez', 'cuando': '27/10/2026 1:30 pm', 'nota': 'Se mojaron con la lluvia'},
      ],
    };

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  test('Mi panel trae lo que espera a quien mira en cargas y descargas (y una lista vacía de PHP no rompe nada)', () {
    final p = MiPanel.fromJson({
      'ok': true,
      'datos': {
        'secciones': {'carga': true, 'descarga': false},
      },
      'inventario_por_hacer': {'carga': 3},
    });
    expect(p.ve('carga'), isTrue);
    expect(p.inventarioPorHacer, {'carga': 3});
    expect(MiPanel.fromJson({'ok': true, 'datos': {}, 'inventario_por_hacer': []}).inventarioPorHacer, isEmpty);
  });

  testWidgets('Mi panel: el botón de cada una con su número, y abre su pantalla', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'datos': {
            'secciones': {'metas': false, 'pedidos': false, 'carga': true, 'descarga': false},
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
          'inventario_por_hacer': {'carga': 3},
        });
      }
      return respuestaJson({...inicioJson(), 'tipo': 'carga', 'titulo': 'Carga de compra'});
    }));
    final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
        'permisos': {},
        'herramientas_propias': [],
      });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Carga de compra'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'lo que espera un paso suyo');
    expect(find.text('Descarga de inventario'), findsNothing, reason: 'su rol no la ve');
    expect(find.text('Tu rol todavía no tiene nada que mostrar aquí.'), findsNothing);

    await tester.tap(find.text('Carga de compra'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/inventario/carga/inicio'));
    expect(find.text('Las solicitudes de carga, de la tienda a la compra recibida.'), findsOneWidget);
  });

  testWidgets('la lista: las pestañas con su número, la tarjeta con su paso, cambiar de pestaña y buscar', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      // Como el servidor: contesta la pestaña que se le pidió (la app se queda con la que diga la respuesta).
      return respuestaJson({'success': true, ...inicioJson(items: [itemJson(id: 32, acciones: const [])]), 'vista': r.url.queryParameters['vista'] ?? 'por_hacer'}
        ..remove('vistas'));
    }));
    await tester.pumpWidget(MaterialApp(home: InventarioPantalla(api: api, tipo: 'descarga')));
    await tester.pumpAndSettle();

    expect(pedidas.single.url.path, endsWith('/mi-panel/inventario/descarga/inicio'));
    expect(pedidas.single.url.queryParameters['vista'], 'por_hacer');
    expect(find.text('Descarga de inventario'), findsOneWidget);
    expect(find.text('Por hacer · 1'), findsOneWidget);
    expect(find.text('Rechazadas · 0'), findsOneWidget, reason: 'el nombre de la pestaña lo dice el servidor');
    expect(find.text('Descarga #31'), findsOneWidget);
    expect(find.text('Solicitada'), findsOneWidget);
    expect(find.text('Producto dañado en el almacén'), findsOneWidget);
    expect(find.text('🏬 GHMOIL · Pidió Ana Pérez · hace 3 h'), findsOneWidget);
    expect(find.text('2 productos · 5 u'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '📋 Verificar'), findsOneWidget, reason: 'el primer paso es el botón de la tarjeta');

    await tester.tap(find.text('En curso · 2'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/inventario/descarga/datos'));
    expect(pedidas.last.url.queryParameters['vista'], 'en_curso');
    expect(find.text('Descarga #32'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Ver detalle'), findsOneWidget, reason: 'sin un paso suyo');

    await tester.enterText(find.byType(TextField), 'dañado');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters['q'], 'dañado');
    expect(pedidas.last.url.queryParameters['vista'], 'en_curso');
  });

  testWidgets('el botón de la tarjeta abre la hoja con el cuadro del paso; hecho, se repinta y la lista se pone al día', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final hecha = itemJson(acciones: const [], estado: 'Verificada', color: 'primary');
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') {
        return respuestaJson({
          'success': true,
          'msg': 'Solicitud verificada.',
          'detalle': detalleJson(item: hecha, historial: [
            {'que': 'Solicitud de descarga creada', 'quien': 'Ana Pérez', 'cuando': '27/10/2026 1:30 pm', 'nota': ''},
            {'que': 'Verificada por Operaciones', 'quien': 'Luis Gómez', 'cuando': '27/10/2026 2:00 pm', 'nota': 'Revisé las cajas'},
          ]),
        });
      }
      if (r.url.path.endsWith('/mi-panel/inventario/descarga/31')) return respuestaJson(detalleJson());
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      return respuestaJson({'success': true, ...inicioJson(items: [hecha])}..remove('vistas'));
    }));
    await tester.pumpWidget(MaterialApp(home: InventarioPantalla(api: api, tipo: 'descarga')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '📋 Verificar'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/mi-panel/inventario/descarga/31'));
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'el paso de la tarjeta abre su cuadro en cuanto llega el detalle');
    expect(find.text('Qué revisaste y por qué procede la descarga'), findsOneWidget);
    final confirmar = find.widgetWithText(FilledButton, 'Confirmar');
    expect(tester.widget<FilledButton>(confirmar).onPressed, isNull, reason: 'obligatoria: no se confirma vacía');
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Revisé las cajas');
    await tester.pump();
    await tester.tap(confirmar);
    await tester.pumpAndSettle();

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/mi-panel/inventario/descarga/31/accion'));
    expect(envio.bodyFields, {'accion': 'verificar', 'nota': 'Revisé las cajas'});
    expect(find.text('Solicitud verificada.'), findsOneWidget);
    expect(find.text('Verificada'), findsOneWidget, reason: 'la hoja se repinta con el detalle que devuelve');
    expect(find.text('Lo hace otra persona · Cerrar'), findsOneWidget, reason: 'ya no le toca: autoriza Dirección');
    expect(pedidas.where((r) => r.url.path.endsWith('/descarga/datos')), hasLength(1), reason: 'la lista de detrás se pone al día');

    await tester.dragUntilVisible(find.text('Verificada por Operaciones'), find.byType(ListView), const Offset(0, -200));
    expect(find.text('Luis Gómez · 27/10/2026 2:00 pm'), findsOneWidget);
    expect(find.text('“Revisé las cajas”'), findsOneWidget);
    final nuevo = tester.getTopLeft(find.text('Verificada por Operaciones')).dy;
    final viejo = tester.getTopLeft(find.text('Solicitud de descarga creada')).dy;
    expect(nuevo, lessThan(viejo), reason: 'lo último arriba, como la web');
  });

  testWidgets('la hoja: los datos, la nota, los productos y los pasos; cancelar el cuadro no manda nada', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      return respuestaJson(detalleJson());
    }));
    await tester.pumpWidget(MaterialApp(home: InventarioDetallePantalla(api: api, tipo: 'descarga', item: itemJson())));
    await tester.pumpAndSettle();

    expect(find.text('Descarga #31'), findsOneWidget, reason: 'el número, en el título');
    expect(find.byType(AlertDialog), findsNothing, reason: 'tocar la tarjeta no abre ningún paso');
    expect(find.text('Motivo'), findsOneWidget);
    expect(find.text('Producto dañado en el almacén'), findsOneWidget);
    expect(find.text('Nota de la solicitud'), findsOneWidget);
    expect(find.text('Aceite 20W50'), findsOneWidget);
    expect(find.text('AC-20'), findsOneWidget);
    expect(find.text('📋 Verificar'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);

    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.text('Motivo del rechazo'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);

    await tester.dragUntilVisible(find.text('Abrir en el sistema'), find.byType(ListView), const Offset(0, -200));
    expect(find.text('Abrir en el sistema'), findsOneWidget);
  });

  // Desde el 28 oct 2026 «cargar como compra» es un flujo nativo (`compra_telefono_test.dart`): su botón ya no lleva la ↗ de
  // «se abre en el sistema», y el de la tarjeta lo abre directamente (allí se prueba).
  testWidgets('una carga: «Verificar y cargar como compra» va a su pantalla, sin cuadro; los demás pasos de dos en dos', (tester) async {
    telefono(tester);
    final carga = {
      ...itemJson(acciones: const [
        {'clave': 'verificar', 'etiqueta': '📋 Verificar y cargar como compra', 'estilo': 'principal', 'enlace': '/purchases/create?solicitud_carga=9', 'pide_texto': false},
        {'clave': 'devolver', 'etiqueta': '↩️ Devolver a la tienda', 'estilo': 'aviso', 'pregunta': '¿Qué tiene que corregir la tienda?', 'obligatoria': true, 'pide_texto': true},
        {'clave': 'anular', 'etiqueta': 'Anular', 'estilo': 'peligro', 'pregunta': '¿Por qué se anula?', 'obligatoria': true, 'pide_texto': true},
      ]),
      'id': 9,
      'numero': 'SC-0009',
      'contraparte_et': 'Proveedor',
      'contraparte': 'Distribuidora Andina',
      'documento_et': 'Factura',
      'documento': 'F-000981',
    };
    final api = Api(cliente: MockClient((r) async => respuestaJson({'success': true, ...carga, 'lineas': [], 'nota': '', 'historial': []})));
    await tester.pumpWidget(MaterialApp(home: InventarioDetallePantalla(api: api, tipo: 'carga', item: carga)));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing, reason: 'un paso con enlace es su pantalla (lleva precios), sin cuadro');
    expect(find.text('📋 Verificar y cargar como compra'), findsOneWidget, reason: 'sin ↗: es un flujo de la app, no el sistema');
    expect(find.text('↩️ Devolver a la tienda'), findsOneWidget);
    // Por el botón, no por su letra: uno que parte su texto en dos líneas la lleva más arriba.
    double arriba(String t) => tester.getTopLeft(find.ancestor(of: find.text(t), matching: find.byType(BotonDelPaso))).dy;
    final verificar = arriba('📋 Verificar y cargar como compra');
    final devolver = arriba('↩️ Devolver a la tienda');
    final anular = arriba('Anular');
    expect(verificar, lessThan(devolver), reason: 'tres pasos: el primero a lo ancho, arriba');
    expect(devolver, anular, reason: 'y los otros dos en la misma fila');
    expect(find.text('Distribuidora Andina'), findsOneWidget);
    expect(find.text('F-000981'), findsOneWidget);
  });

  testWidgets('la carga con su compra: lo que pidió la tienda, la compra con precios, los gastos y el documento', (tester) async {
    telefono(tester);
    final carga = {
      ...itemJson(id: 45, acciones: const []),
      'numero': 'SC-0045',
      'presidencia': 'Sin verificar por presidencia',
      'presidencia_hecho': false,
    };
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          ...detalleJson(item: carga),
          'precios': true,
          'adjuntos': [
            {'de': 'tienda', 'tipo': 'documento', 'nombre': 'factura-981.pdf', 'url': 'https://sistema.grupohmvenezuela.com/uploads/documents/factura-981.pdf'},
          ],
          'compra_detalle': {
            'ref': 'C-0045',
            'fecha': '28/10/2026',
            'estado': 'Recibida',
            'factura': 'F-000981',
            'notas': '',
            'lineas': [
              {'producto': 'Aceite 20W50', 'sku': 'AC-20', 'cantidad': '2 cajas', 'precio': '\$150,00 / caja', 'descuento': '−20 %', 'gasto': '+\$1,00 / u de gastos', 'costo_u': '\$11,00 / u', 'total': '\$240,00'},
            ],
            'totales': [
              ['Subtotal', '\$240,00'],
              ['Total de la factura', '\$240,00'],
            ],
            'gastos': [
              ['Flete', '\$24,00'],
            ],
          },
        })));
    await tester.pumpWidget(MaterialApp(home: InventarioDetallePantalla(api: api, tipo: 'carga', item: carga)));
    await tester.pumpAndSettle();

    expect(find.text('El botón «Verificado por presidencia» le sale solo a la presidencia, en su Mi panel.'), findsOneWidget);
    expect(find.text('Factura, comprobante y fotos'), findsOneWidget);
    expect(find.text('factura-981.pdf'), findsOneWidget);
    await tester.dragUntilVisible(find.text('La compra C-0045'), find.byType(Scrollable).first, const Offset(0, -200));
    expect(find.text('Recibida · 28/10/2026'), findsOneWidget);
    expect(find.text('\$150,00 / caja · −20 % · +\$1,00 / u de gastos → costo \$11,00 / u'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Total de la factura'), find.byType(Scrollable).first, const Offset(0, -200));
    await tester.dragUntilVisible(find.text('GASTOS QUE VAN AL COSTO, NO A LA DEUDA'), find.byType(Scrollable).first, const Offset(0, -200));
    expect(find.text('Flete'), findsOneWidget);
    expect(find.text('Los precios los ven compras, Dirección y la presidencia.'), findsNothing, reason: 'este ve los precios');
    await tester.dragUntilVisible(find.text('Lo que pidió la tienda'), find.byType(Scrollable).first, const Offset(0, -200));
    expect(find.text('Productos'), findsNothing, reason: 'con compra, la lista es lo que pidió la tienda');
  });

  testWidgets('la carga con sus pestañas por paso (c8ae1905): el servidor elige la pestaña, se ve su ayuda y su vacío', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson({
        'ok': true,
        'tipo': 'carga',
        'titulo': 'Carga de compra',
        'vistas': [
          {'clave': 'por_cargar', 'nombre': 'Por cargar', 'ayuda': 'Las que pidió una tienda y compras aún no carga.'},
          {'clave': 'por_recibir', 'nombre': 'Esperando recibido', 'ayuda': 'Compras cargadas que Dirección aún no recibe.'},
          {'clave': 'por_presidencia', 'nombre': 'Esperando presidencia', 'ayuda': 'Recibidas, sin verificar por presidencia.'},
          {'clave': 'cerradas', 'nombre': 'Cerradas', 'ayuda': 'Verificadas por presidencia y anuladas.'},
        ],
        // Sin vista, o con una que no existe, el servidor abre la primera donde algo espera a quien mira.
        'vista': 'por_recibir',
        'conteos': {'por_cargar': 0, 'por_recibir': 0, 'por_presidencia': 0, 'cerradas': 3},
        'items': <Object>[],
        'mas': false,
      });
    }));
    await tester.pumpWidget(MaterialApp(home: InventarioPantalla(api: api, tipo: 'carga')));
    await tester.pumpAndSettle();

    expect(pedidas.single.path, endsWith('/mi-panel/inventario/carga/inicio'));
    expect(find.text('Esperando recibido · 0'), findsOneWidget);
    expect(find.text('Compras cargadas que Dirección aún no recibe.'), findsOneWidget, reason: 'la ayuda de la pestaña abierta');
    expect(find.text('Nada esperando el recibido'), findsOneWidget);
    expect(find.text('Ninguna anulada'), findsNothing, reason: 'las claves viejas ya no mandan en la carga');
  });

  testWidgets('la descarga con sus cinco pestañas por paso (bfced071), y una clave que la app no conoce', (tester) async {
    telefono(tester);
    var vista = 'por_autorizar';
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          'ok': true,
          'tipo': 'descarga',
          'titulo': 'Descarga de inventario',
          'vistas': [
            {'clave': 'por_verificar', 'nombre': 'Por verificar', 'ayuda': 'Pedidas por una tienda, sin verificar.'},
            {'clave': 'por_autorizar', 'nombre': 'Por autorizar', 'ayuda': 'Verificadas, esperando a Dirección.'},
            {'clave': 'por_procesar', 'nombre': 'Por procesar', 'ayuda': 'Autorizadas, sin descontar el stock.'},
            {'clave': 'por_presidencia', 'nombre': 'Esperando presidencia', 'ayuda': 'Procesadas, sin verificar por presidencia.'},
            {'clave': 'nueva_cosa', 'nombre': 'Otra cosa', 'ayuda': 'Una pestaña que la app no conoce.'},
          ],
          'vista': vista,
          'conteos': {'por_verificar': 0, 'por_autorizar': 0, 'por_procesar': 0, 'por_presidencia': 0, 'nueva_cosa': 0},
          'items': <Object>[],
          'mas': false,
        })));
    await tester.pumpWidget(MaterialApp(home: InventarioPantalla(api: api, tipo: 'descarga')));
    await tester.pumpAndSettle();
    expect(find.text('Nada por autorizar'), findsOneWidget);
    expect(find.text('Las descargas verificadas salen aquí hasta que Dirección las autorice.'), findsOneWidget);
    expect(find.text('Verificadas, esperando a Dirección.'), findsOneWidget, reason: 'la ayuda de la pestaña');

    vista = 'nueva_cosa';
    await tester.tap(find.text('Otra cosa · 0'));
    await tester.pumpAndSettle();
    expect(find.text('Nada en «Otra cosa»'), findsOneWidget, reason: 'sin texto propio, el nombre de la pestaña');
  });
}
