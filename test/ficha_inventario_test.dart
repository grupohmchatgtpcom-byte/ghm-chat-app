import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Una descarga verificada por Operaciones, por autorizar, como la arma `AvisoDescarga::ficha`.
Map<String, dynamic> descargaSnap(int id) => {
      'formato': 'evento',
      'evento': 'verificada',
      'titulo': 'Verificada por Operaciones (por autorizar)',
      'emoji': '📋',
      'color_cab': '#7c3aed',
      'id': id,
      'numero': 'Descarga #$id',
      'tienda': 'GHMOIL',
      'contraparte_et': 'Motivo',
      'contraparte': 'Producto dañado en el almacén',
      'documento_et': 'Ajuste de stock',
      'documento': '',
      'compra': '',
      'solicitante': 'Ana Pérez',
      'estado': 'Verificada',
      'estado_color': 'primary',
      'estado_detalle': '',
      'presidencia': '',
      'presidencia_hecho': false,
      'productos': 2,
      'unidades': '5',
      'lineas': [
        {'producto': 'Aceite 20W50', 'cantidad': '3'},
        {'producto': 'Filtro de aire', 'cantidad': '2'},
      ],
      'mas_lineas': 0,
      'detalle': 'Revisé las cajas en el depósito',
      'quien': 'Luis Gómez',
      'cuando': '27/10/2026 1:30 pm',
      'link': '/descargas/$id',
    };

/// Una carga de compra ya procesada, con la presidencia por verificar, como la arma `AvisoCarga::ficha`.
Map<String, dynamic> cargaSnap(int id) => {
      'formato': 'evento',
      'evento': 'procesada',
      'titulo': 'Procesada',
      'emoji': '✅',
      'color_cab': '#15803d',
      'id': id,
      'numero': 'SC-00$id',
      'tienda': 'TECNOGHM',
      'contraparte_et': 'Proveedor',
      'contraparte': 'Distribuidora Andina',
      'documento_et': 'Factura',
      'documento': 'F-000981',
      'compra': 'PO2026/0045',
      'solicitante': 'María Díaz',
      'estado': 'Procesada',
      'estado_color': 'success',
      'estado_detalle': 'La compra quedó recibida en el depósito.',
      'presidencia': 'Por verificar por presidencia',
      'presidencia_hecho': false,
      'productos': 8,
      'unidades': '120',
      'lineas': [
        for (var i = 1; i <= 6; i++) {'producto': 'Producto $i', 'cantidad': '${i * 2} und.'},
      ],
      'mas_lineas': 2,
      'detalle': '',
      'quien': '',
      'cuando': '27/10/2026 11:02 am',
      'link': '/solicitudes-carga/$id',
    };

FichaAccion fichaDe(String tipo, Map<String, dynamic> snap) =>
    FichaAccion(clave: tipo, entidadTipo: tipo, entidadId: snap['id'] as int, snapshot: snap);

/// El servidor de mentira: el GET de los botones contesta lo de [porTipo] y el POST de un paso, [alHacer].
Api apiCon(List<http.Request> pedidas, {Map<String, Map<String, dynamic>> porTipo = const {}, http.Response? alHacer}) => Api(
      cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return alHacer ?? respuestaJson({'ok': true, 'msg': 'Listo.'});
        final tipo = r.url.queryParameters['tipo'] ?? '';
        return respuestaJson({'ok': true, 'tipo': tipo, 'fichas': porTipo[tipo] ?? const <String, dynamic>{}});
      }),
    );

Future<void> pintar(WidgetTester tester, Api api, List<FichaAccion> fichas, {bool enHilo = false}) => tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              for (final f in fichas) TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api, mensajeId: 9, enHilo: enHilo)),
            ],
          ),
        ),
      ),
    ));

const _rechazar = {
  'clave': 'rechazar',
  'etiqueta': 'Rechazar',
  'estilo': 'peligro',
  'pide_texto': true,
  'pregunta': 'Motivo del rechazo',
  'obligatoria': true,
};

const _procesar = {
  'clave': 'procesar',
  'etiqueta': '✅ Procesar descarga',
  'estilo': 'principal',
  'pide_texto': true,
  'pregunta': 'Observación (opcional)',
  'obligatoria': false,
  'ayuda': 'Se descuentan las cantidades del stock de la ubicación.',
};

/// Las fichas de cargas de compra y descargas de inventario (27 oct 2026): `renderizarTarjetaInventario` y
/// `cargarAccionesInventario` de la web.
void main() {
  testWidgets('una descarga y una carga se pintan con sus datos, como en la web', (tester) async {
    final d = fichaDe('descarga', descargaSnap(31));
    final c = fichaDe('solicitud_carga', cargaSnap(12));
    expect(tipoDeFicha(d), TipoFicha.descarga);
    expect(tipoDeFicha(c), TipoFicha.solicitudCarga);
    expect(comentariosDe(d)?.tipo, 'descarga', reason: 'su hilo de comentarios es el de la descarga');
    expect(comentariosDe(d)?.titulo, 'Descarga #31 · GHMOIL');
    expect(comentariosDe(c)?.tipo, 'solicitud_carga');
    expect(comentariosDe(c)?.titulo, 'SC-0012 · TECNOGHM');
    expect(c.titulo, 'Solicitud de carga');

    final pedidas = <http.Request>[];
    await pintar(tester, apiCon(pedidas), [d, c]);
    await tester.pumpAndSettle();

    // La descarga.
    expect(find.text('📋 VERIFICADA POR OPERACIONES (POR AUTORIZAR)'), findsOneWidget);
    expect(find.text('Descarga #31'), findsOneWidget);
    expect(find.text('GHMOIL · Pidió Ana Pérez'), findsOneWidget);
    expect(find.text('Verificada'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Verificada')).style?.color, const Color(0xFF6D28D9), reason: '`primary`, en violeta (`invChips`)');
    expect(find.text('Motivo'), findsOneWidget);
    expect(find.text('Producto dañado en el almacén'), findsOneWidget);
    expect(find.text('Ajuste de stock'), findsNothing, reason: 'sin ajuste todavía, esa fila no sale');
    expect(find.text('PRODUCTOS · 2 (5)'), findsOneWidget);
    expect(find.text('Aceite 20W50'), findsOneWidget);
    expect(find.text('Filtro de aire'), findsOneWidget);
    expect(find.text('📝 Revisé las cajas en el depósito'), findsOneWidget);
    expect(find.textContaining('Luis Gómez · 27/10/2026 1:30 pm'), findsOneWidget);

    // La carga.
    expect(find.text('✅ PROCESADA'), findsOneWidget);
    expect(find.text('SC-0012'), findsOneWidget);
    expect(find.text('TECNOGHM · Pidió María Díaz'), findsOneWidget);
    expect(find.text('Procesada'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Procesada')).style?.color, const Color(0xFF15803D), reason: '`success`, en verde');
    expect(find.text('Por verificar por presidencia'), findsOneWidget);
    expect(find.text('La compra quedó recibida en el depósito.'), findsOneWidget);
    expect(find.text('Proveedor'), findsOneWidget);
    expect(find.text('Distribuidora Andina'), findsOneWidget);
    expect(find.text('F-000981'), findsOneWidget);
    expect(find.text('PO2026/0045'), findsOneWidget);
    expect(find.text('PRODUCTOS · 8 (120)'), findsOneWidget);
    expect(find.text('Producto 6'), findsOneWidget);
    expect(find.text('12 und.'), findsOneWidget);
    expect(find.text('y 2 productos más'), findsOneWidget);

    expect(find.text('Abrir ↗'), findsNWidgets(2));
    expect(find.text('Este documento ya no existe.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Abrir» de una carga o una descarga abre su dashboard NATIVO de Mi panel, no la pantalla web (3 nov 2026)',
      (tester) async {
    final descarga = fichaDe('descarga', descargaSnap(31));
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/mi-panel/inventario/descarga/31')) {
        return respuestaJson({'ok': true, 'numero': 'Descarga #31', 'estado': 'Verificada', 'estado_color': 'primary', 'lineas': <Object>[]});
      }
      if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Listo.'});
      return respuestaJson({'ok': true, 'fichas': const <String, dynamic>{}});
    }));
    await pintar(tester, api, [descarga]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Abrir ↗'));
    await tester.pumpAndSettle();

    expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/inventario/descarga/31')), isTrue,
        reason: 'pide el MISMO detalle que Mi panel, no un enlace web');
    // La ficha de atrás también dice «Descarga #31»: se identifica el dashboard nativo por su AppBar y por un texto
    // que solo él pinta.
    expect(find.widgetWithText(AppBar, 'Descarga #31'), findsOneWidget, reason: 'el dashboard nativo abierto, con el numero en su cabecera');
    expect(find.text('Sin productos.'), findsOneWidget, reason: 'propio de InventarioDetallePantalla');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pide los botones de todas las fichas de una vez por tipo, los enseña y pone el estado de hoy', (tester) async {
    final pedidas = <http.Request>[];
    final api = apiCon(pedidas, porTipo: {
      'descarga': {
        '41': {
          'existe': true,
          'estado': 'Autorizada por Dirección',
          'estado_color': 'warning',
          'presidencia': '',
          'presidencia_hecho': false,
          'acciones': [_procesar, _rechazar],
        },
        '42': {'existe': false},
      },
      'solicitud_carga': {
        '43': {
          'existe': true,
          'estado': 'Por verificar',
          'estado_color': 'info',
          'presidencia': '',
          'presidencia_hecho': false,
          'acciones': [
            {
              'clave': 'verificar',
              'etiqueta': '📋 Verificar y cargar como compra',
              'estilo': 'principal',
              'enlace': '/purchases/create?solicitud_carga=43',
              'pide_texto': false,
            },
          ],
        },
      },
    });
    await pintar(tester, api, [
      fichaDe('descarga', descargaSnap(41)),
      fichaDe('descarga', descargaSnap(42)),
      fichaDe('solicitud_carga', cargaSnap(43)),
    ]);
    await tester.pumpAndSettle();

    expect(pedidas, hasLength(2), reason: 'una petición por tipo, con todas sus fichas');
    final descargas = pedidas.singleWhere((r) => r.url.queryParameters['tipo'] == 'descarga');
    expect(descargas.method, 'GET');
    expect(descargas.url.path, endsWith('/ajax/ficha_inventario'));
    expect(descargas.url.queryParameters['ids'], '41,42');
    expect(pedidas.singleWhere((r) => r.url.queryParameters['tipo'] == 'solicitud_carga').url.queryParameters['ids'], '43');

    expect(find.text('✅ Procesar descarga'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);
    expect(find.text('Autorizada por Dirección'), findsOneWidget, reason: 'el estado de hoy, no el del paso que mandó la ficha');
    expect(find.text('Verificada'), findsOneWidget, reason: 'la que ya no existe se queda con el de su ficha');
    expect(find.text('Este documento ya no existe.'), findsOneWidget);
    expect(find.text('Por verificar'), findsOneWidget);
    expect(find.text('La compra quedó recibida en el depósito.'), findsNothing, reason: 'el detalle era del estado de antes');
    expect(find.text('📋 Verificar y cargar como compra'), findsOneWidget, reason: 'sin ↗: desde el 28 oct 2026 es el flujo nativo de la app');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dentro del hilo de comentarios va sin botones y no los pide', (tester) async {
    final pedidas = <http.Request>[];
    await pintar(tester, apiCon(pedidas), [fichaDe('solicitud_carga', cargaSnap(61))], enHilo: true);
    await tester.pumpAndSettle();
    expect(pedidas, isEmpty);
    expect(find.text('SC-0061'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un paso con nota obligatoria no sale sin ella; con ella manda tipo, id, accion y nota', (tester) async {
    final pedidas = <http.Request>[];
    final api = apiCon(
      pedidas,
      porTipo: {
        'descarga': {
          '51': {'existe': true, 'estado': 'Verificada', 'estado_color': 'primary', 'presidencia': '', 'presidencia_hecho': false, 'acciones': [_rechazar]},
        },
      },
      alHacer: respuestaJson({'ok': true, 'msg': 'Solicitud rechazada.'}),
    );
    await pintar(tester, api, [fichaDe('descarga', descargaSnap(51))]);
    await tester.pumpAndSettle();
    expect(pedidas, hasLength(1));

    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Motivo del rechazo'), findsOneWidget);
    final confirmar = find.widgetWithText(FilledButton, 'Confirmar');
    expect(tester.widget<FilledButton>(confirmar).onPressed, isNull, reason: 'sin la nota no se confirma');
    await tester.tap(confirmar, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'el cuadro sigue abierto');

    await tester.enterText(find.byType(TextField), '  Las cajas están completas  ');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirmar).onPressed, isNotNull);
    await tester.tap(confirmar);
    await tester.pumpAndSettle();

    final post = pedidas.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, endsWith('/ajax/ficha_inventario'));
    expect(post.bodyFields, {'tipo': 'descarga', 'id': '51', 'accion': 'rechazar', 'nota': 'Las cajas están completas'});
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('✅ Solicitud rechazada.'), findsOneWidget);
    final gets = pedidas.where((r) => r.method == 'GET').toList();
    expect(gets, hasLength(2), reason: 'hecho el paso, los botones de esa ficha se vuelven a pedir');
    expect(gets.last.url.queryParameters['ids'], '51');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un paso que ya no toca dice por qué y la ficha se pone al día', (tester) async {
    final pedidas = <http.Request>[];
    final api = apiCon(
      pedidas,
      porTipo: {
        'descarga': {
          '52': {'existe': true, 'estado': 'Autorizada por Dirección', 'estado_color': 'warning', 'presidencia': '', 'presidencia_hecho': false, 'acciones': [_procesar]},
        },
      },
      alHacer: respuestaJson({'error': 'Eso ya no se puede hacer desde aquí: la ficha se pone al día.'}, 422),
    );
    await pintar(tester, api, [fichaDe('descarga', descargaSnap(52))]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('✅ Procesar descarga'));
    await tester.pumpAndSettle();
    expect(find.text('Se descuentan las cantidades del stock de la ubicación.'), findsOneWidget, reason: 'la ayuda del paso');
    // La observación es opcional: se confirma vacía.
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    expect(pedidas.singleWhere((r) => r.method == 'POST').bodyFields, {'tipo': 'descarga', 'id': '52', 'accion': 'procesar', 'nota': ''});
    expect(find.text('⚠️ Eso ya no se puede hacer desde aquí: la ficha se pone al día.'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'GET'), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Verificar y cargar como compra» de una carga abre el flujo nativo; guardada, avisa, repasa el chat y vuelve a pedir los botones', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pedidas = <http.Request>[];
    var guardada = false;
    var cambios = 0;
    // Como el servidor: los botones de hoy (sin el paso, ya guardada), el borrador, la cuenta con lo que se le manda
    // (2 cajas de 12 a $50 la caja) y guardar con el mensaje de `store()`.
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      final p = r.url.path;
      if (p.endsWith('/carga/71/compra/calcular')) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        final l = (d['lineas'] as List).cast<Map<String, dynamic>>();
        final total = l.fold<double>(0, (a, x) => a + (x['precio'] as num) * (x['cajas'] as num));
        return respuestaJson({
          'success': true,
          'lineas': [
            for (final x in l)
              {'costo_total': (x['precio'] as num) * (x['cajas'] as num), 'costo_unit': (x['precio'] as num) / 12, 'costo_final_unit': (x['precio'] as num) / 12, 'sin_precio': false},
          ],
          'totales': {'total_proveedor': total, 'bruto': total},
          'pronto_malo': false,
        });
      }
      if (p.endsWith('/carga/71/compra') && r.method == 'GET') {
        return respuestaJson({
          'success': true,
          'no_soportado': null,
          'solicitud': {'id': 71, 'numero': 'SC-0071', 'version': '2026-10-28 09:00:00', 'tienda': 'TECNOGHM'},
          'proveedor': {'id': 40, 'nombre': 'Distribuidora Andina', 'empresa': '', 'plazo': null, 'plazo_tipo': 'days'},
          'ref_sugerida': 'C-2026-0101',
          'correlativo': 'F-000981',
          'fecha': '2026-10-28T09:00',
          'notas': '',
          'tasas': {'bcv': 'BCV', 'euro': 'Euro', 'usdt': 'USDT'},
          'repartos': {'valor': 'Valor', 'litros': 'Litros', 'peso': 'Peso', 'unidades': 'Unidades'},
          'empaques': {'caja': 'Caja', 'bulto': 'Bulto', 'unidad': 'Unidad'},
          'lineas': [
            {'variation_id': 801, 'product_id': 80, 'nombre': 'Aceite 15W40', 'sku': 'AC-15', 'empaque': 'caja', 'uds': 12, 'cajas': 2, 'precio': 50, 'desc_tipo': 'pct', 'desc_valor': 0, 'gasto_fijo': 0},
          ],
          'omitidas': [],
          'adjuntos_tienda': [],
          'limites': {'max': 4, 'bytes': 5000000, 'max_nombre': 150, 'ext_documento': ['pdf'], 'ext_foto': ['jpg']},
        });
      }
      if (p.endsWith('/carga/71/compra') && r.method == 'POST') {
        guardada = true;
        return respuestaJson({'success': true, 'msg': 'Compra C-0101 creada: queda pendiente de pasar a Recibido.', 'compra': 'C-0101', 'detalle': null});
      }
      return respuestaJson({
        'ok': true,
        'tipo': 'solicitud_carga',
        'fichas': {
          '71': {
            'existe': true,
            'estado': guardada ? 'Verificada' : 'Por verificar',
            'estado_color': 'info',
            'presidencia': '',
            'presidencia_hecho': false,
            'acciones': guardada
                ? []
                : [
                    {'clave': 'verificar', 'etiqueta': '📋 Verificar y cargar como compra', 'estilo': 'principal', 'enlace': '/purchases/create?solicitud_carga=71', 'pide_texto': false},
                  ],
          },
        },
      });
    }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TarjetaFicha(
            ficha: fichaDe('solicitud_carga', cargaSnap(71)),
            contexto: ContextoFicha(api: api, mensajeId: 9, miId: 3, alCambiar: () => cambios++, local: AlmacenEnMemoria()),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('📋 Verificar y cargar como compra'), findsOneWidget, reason: 'sin ↗: es un flujo de la app, no el sistema');

    await tester.tap(find.text('📋 Verificar y cargar como compra'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Cargar la compra'), findsOneWidget, reason: 'la pantalla nativa, no la web');
    expect(find.text('SC-0071 · TECNOGHM'), findsOneWidget);
    expect(pedidas.where((r) => r.url.path.endsWith('/mi-panel/inventario/carga/71/compra')), hasLength(1));

    await tester.ensureVisible(find.text('USDT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USDT'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Guardar compra pendiente'));
    await tester.pumpAndSettle();

    expect(guardada, isTrue);
    expect(find.text('Cargar la compra'), findsNothing, reason: 'guardada, vuelve al chat');
    expect(find.text('✅ Compra C-0101 creada: queda pendiente de pasar a Recibido.'), findsOneWidget);
    expect(cambios, 1, reason: 'el chat repasa sus mensajes: la carga mandó su ficha nueva');
    expect(pedidas.where((r) => r.url.path.endsWith('/ajax/ficha_inventario')), hasLength(2), reason: 'los botones de esa ficha se vuelven a pedir');
    expect(find.text('Verificada'), findsOneWidget, reason: 'el estado de hoy');
    expect(find.text('📋 Verificar y cargar como compra'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('solicitud de ajuste de inventario: se pinta como ficha propia (no Solicitud de Pago) con cifras, líder y botones', (tester) async {
    final snap = <String, dynamic>{
      'formato': 'evento',
      'evento': 'solicitada',
      'titulo': 'Solicitud de ajuste creada',
      'emoji': '🆕',
      'color_cab': '#2563eb',
      'id': 7,
      'numero': 'Ajuste #7',
      'tienda': 'GHM OIL GTO',
      'lider': 'Isaac Daniel González Rivas',
      'contraparte_et': 'Motivo',
      'contraparte': 'SALIDA PARA LLENADO 0233',
      'documento_et': '',
      'documento': '',
      'compra': '',
      'solicitante': 'DIOFELIX RIVAS',
      'estado': 'Solicitada',
      'estado_color': 'info',
      'estado_detalle': 'Deuda estimada al líder: \$0.30',
      'presidencia': '',
      'presidencia_hecho': false,
      'mostrar_cifras': true,
      'monto_faltante': 0.30,
      'monto_sobrante': 0,
      'neta': -0.30,
      'productos': 1,
      'unidades': '30 uds',
      'lineas': [
        {'producto': 'PAILA 20W50 VENEMAX', 'cantidad': 'Falta -30'},
      ],
      'mas_lineas': 0,
      'detalle': 'REALIZADO POR DIOFELIX RIVAS',
      'quien': 'DIOFELIX RIVAS',
      'cuando': '11/12/2026 9:33 am',
      'link': '/solicitudes-ajuste/7',
    };
    final ficha = fichaDe('ajuste_solicitud', snap);
    expect(tipoDeFicha(ficha), TipoFicha.ajusteSolicitud);
    expect(FichaAccion.tituloDe('ajuste_solicitud'), 'Solicitud de ajuste');
    expect(comentariosDe(ficha), (tipo: 'ajuste_solicitud', id: 7, titulo: 'Ajuste #7 · GHM OIL GTO'));

    final pedidas = <http.Request>[];
    final api = apiCon(pedidas, porTipo: {
      'ajuste_solicitud': {
        '7': {
          'existe': true,
          'estado': 'Solicitada',
          'estado_color': 'info',
          'acciones': [
            {
              'clave': 'aprobar',
              'etiqueta': '👍 Aprobar solicitud',
              'estilo': 'principal',
              'pide_texto': false,
              'obligatoria': false,
            },
          ],
        },
      },
    });

    await pintar(tester, api, [ficha]);
    await tester.pumpAndSettle();

    expect(find.text('🆕 SOLICITUD DE AJUSTE CREADA'), findsOneWidget);
    expect(find.text('Solicitud de Pago'), findsNothing);
    expect(find.text('Ajuste #7'), findsOneWidget);
    expect(find.text('Líder de tienda'), findsOneWidget);
    expect(find.text('Isaac Daniel González Rivas'), findsOneWidget);
    expect(find.text('FALTANTE'), findsOneWidget);
    expect(find.text('SOBRANTE'), findsOneWidget);
    expect(find.text('DIFERENCIA NETA'), findsOneWidget);
    expect(find.text('PAILA 20W50 VENEMAX'), findsOneWidget);
    expect(find.text('Falta -30'), findsOneWidget);
    expect(find.text('👍 Aprobar solicitud'), findsOneWidget);

    final getInv = pedidas.where((r) => r.method == 'GET' && r.url.path.endsWith('/ajax/ficha_inventario')).toList();
    expect(getInv, hasLength(1));
    expect(getInv.single.url.queryParameters['tipo'], 'ajuste_solicitud');
    expect(getInv.single.url.queryParameters['ids'], '7');

    await tester.tap(find.text('👍 Aprobar solicitud'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    final postInv = pedidas.where((r) => r.method == 'POST' && r.url.path.endsWith('/ajax/ficha_inventario')).toList();
    expect(postInv, hasLength(1));
    expect(postInv.single.bodyFields['tipo'], 'ajuste_solicitud');
    expect(postInv.single.bodyFields['id'], '7');
    expect(postInv.single.bodyFields['accion'], 'aprobar');
    await tester.pumpWidget(const SizedBox());
  });
}
