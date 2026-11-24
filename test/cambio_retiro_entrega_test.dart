import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cambio_retiro_entrega.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_cambio_negociacion.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _clienteActivo() => {
      'id': 21,
      'nombre': 'Repuestos El Sol',
      'empresa': '',
      'codigo': 'GHM-21',
      'rif': 'J-12345678-9',
      'vendedor': 'Luis Gómez',
      'pedidos_activos': 2,
      'en_ruta': 1,
      'total_activos': 500.5,
    };

Map<String, dynamic> _pedidoOficina() => {
      'id': 701,
      'folio': 'SO-701',
      'fecha': '2026-11-23 10:00:00',
      'total': 320.5,
      'status': 'verificado',
      'status_label': 'Verificado',
      'en_ruta': false,
      'tiene_ruta': false,
      'chofer': null,
      'contact_id': 21,
      'cliente': 'Repuestos El Sol',
      'ubicacion': 'GHM OIL',
      'facturado': true,
      'factura_id': 901,
      'factura_numero': 'FAC-901',
      'descuento': {
        'items': [
          {'clave': 'producto', 'nombre': 'Por producto', 'pct': 10, 'usd': 35.6},
        ],
        'total_pct': 10,
        'total_usd': 35.6,
        'del_dia_pct': 12,
      },
      'modo_actual': 'oficina',
      'modo_actual_label': 'Retiro por oficina',
      'modo_nuevo': 'entrega',
      'modo_nuevo_label': 'Contra camión',
      'antes': {'nombre': 'Contado oficina · Divisa', 'condicion': 'contado', 'moneda': 'divisa', 'vacia': false},
      'nueva': {'nombre': 'Contado contra camión · Divisa', 'condicion': 'contado', 'moneda': 'divisa', 'vacia': false},
      'opciones_modo': [
        {
          'modo': 'oficina',
          'etiqueta': 'Retiro por oficina',
          'descripcion': 'El cliente retira en tienda.',
          'es_actual': true,
          'negociacion': {'nombre': 'Contado oficina · Divisa', 'condicion': 'contado', 'moneda': 'divisa', 'vacia': false},
        },
        {
          'modo': 'entrega',
          'etiqueta': 'Contra camión',
          'descripcion': 'Despacho en ruta con chofer.',
          'es_actual': false,
          'negociacion': {'nombre': 'Contado contra camión · Divisa', 'condicion': 'contado', 'moneda': 'divisa', 'vacia': false},
        },
      ],
      'direccion': 'Av. Libertador Galpón 4',
      'solicitud_abierta': null,
      'puede_armar_ahora': true,
      'lineas': [
        {
          'producto': 'Aceite 15W40 Mineral',
          'sku': 'AC-1540',
          'imagen': null,
          'cantidad': 4,
          'precio': 80.125,
          'precio_lista': 89.0,
          'descuento_pct': 10,
          'subtotal': 320.5,
        },
      ],
      'mas_lineas': 0,
      'candidatos': [
        {
          'id': 45,
          'nombre': 'Carlos Chofer',
          'es_chofer': true,
          'vehiculo': {'nombre': 'NPR Blanco', 'placa': 'A12BC3D'},
          'rutas': [
            {'id': 88, 'estado': 'abierta', 'nombre': 'Abierta', 'paradas': 2, 'se_puede_sumar': true},
          ],
        },
      ],
    };

Map<String, dynamic> _pedidoEnRuta() => {
      'id': 702,
      'folio': 'SO-702',
      'fecha': '2026-11-23 11:15:00',
      'total': 180.0,
      'status': 'ruta',
      'status_label': 'En ruta',
      'en_ruta': true,
      'tiene_ruta': true,
      'chofer': 'Pedro Ruta',
      'contact_id': 21,
      'cliente': 'Repuestos El Sol',
      'ubicacion': 'GHM PRINCIPAL',
      'facturado': false,
      'factura_id': null,
      'factura_numero': null,
      'descuento': {'items': <Object>[], 'total_pct': 0, 'total_usd': 0},
      'modo_actual': 'entrega',
      'modo_actual_label': 'Contra camión',
      'modo_nuevo': 'oficina',
      'modo_nuevo_label': 'Retiro por oficina',
      'antes': {'nombre': 'Crédito · BCV', 'condicion': 'credito', 'moneda': 'bcv', 'vacia': false},
      'nueva': {'nombre': 'Crédito oficina · BCV', 'condicion': 'credito', 'moneda': 'bcv', 'vacia': false},
      'opciones_modo': [
        {
          'modo': 'oficina',
          'etiqueta': 'Retiro por oficina',
          'descripcion': 'El cliente retira en tienda.',
          'es_actual': false,
          'negociacion': {'nombre': 'Crédito oficina · BCV', 'condicion': 'credito', 'moneda': 'bcv', 'vacia': false},
        },
        {
          'modo': 'entrega',
          'etiqueta': 'Contra camión',
          'descripcion': 'Despacho en ruta con chofer.',
          'es_actual': true,
          'negociacion': {'nombre': 'Crédito · BCV', 'condicion': 'credito', 'moneda': 'bcv', 'vacia': false},
        },
      ],
      'direccion': 'Calle 10 Zona Norte',
      'solicitud_abierta': null,
      'puede_armar_ahora': false,
      'lineas': [
        {
          'producto': 'Filtro de Aceite PH8A',
          'sku': 'FL-8',
          'imagen': null,
          'cantidad': 12,
          'precio': 15.0,
          'precio_lista': 15.0,
          'descuento_pct': 0,
          'subtotal': 180.0,
        },
      ],
      'mas_lineas': 0,
      'candidatos': <Object>[],
    };

void _pantallaTelefono(WidgetTester tester, {double ancho = 1080, double dpr = 3}) {
  tester.view.physicalSize = Size(ancho, 2400);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

Future<void> _tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    EstadosNegociacion.olvidar();
    if (Apariencia.instancia.nocturno) {
      Apariencia.instancia.alternar();
    }
  });

  test('la herramienta `cambio_retiro_entrega` está registrada como nativa y en grupos', () {
    expect(herramientasNativas.contains('cambio_retiro_entrega'), isTrue);
    expect(nombreDeHerramienta('cambio_retiro_entrega'), contains('Cambio de retiro y entrega'));
  });

  testWidgets('flujo completo: cliente primero → pedidos activos sin preseleccionar → detalle con factura, descuento y productos → elegir modo y enviar', (tester) async {
    _pantallaTelefono(tester);
    final capturas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      capturas.add(r);
      final p = r.url.path;
      if (p.endsWith('/cambios-retiro-entrega/inicio')) {
        return respuestaJson({
          'ok': true,
          'motivo_min': 10,
          'obs_min': 5,
          'puede_solicitar': true,
          'puede_procesar': true,
          'por_hacer': 1,
          'conv': 7,
        });
      }
      if (p.endsWith('/cambios-retiro-entrega/clientes')) {
        return respuestaJson({
          'ok': true,
          'clientes': [_clienteActivo()],
        });
      }
      if (p.endsWith('/cambios-retiro-entrega/clientes/21/pedidos')) {
        return respuestaJson({
          'ok': true,
          'pedidos': [_pedidoOficina(), _pedidoEnRuta()],
        });
      }
      if (p.endsWith('/cambios-retiro-entrega/pedidos/701')) {
        return respuestaJson({'ok': true, 'pedido': _pedidoOficina()});
      }
      if (p.endsWith('/cambios-retiro-entrega/pedidos/702')) {
        return respuestaJson({'ok': true, 'pedido': _pedidoEnRuta()});
      }
      if (p.endsWith('/cambios-retiro-entrega') && r.method == 'POST') {
        return respuestaJson({
          'ok': true,
          'msg': 'Solicitud enviada a Cambios de negociación.',
          'solicitud': {'id': 55, 'estado': 'por_procesar', 'factura': 'FAC-901'},
        });
      }
      return respuestaJson({'ok': false, 'msg': 'Ruta no esperada: $p'}, 404);
    }));

    await tester.pumpWidget(MaterialApp(home: CambioRetiroEntregaPantalla(api: api, conv: 7)));
    await tester.pumpAndSettle();

    // Paso 1: seleccionar al cliente primero
    expect(find.text('Repuestos El Sol'), findsOneWidget);
    expect(find.text('2 pedidos activos'), findsOneWidget);
    expect(find.text('1 en ruta'), findsOneWidget);
    await _tocar(tester, find.byKey(const ValueKey('ret_cliente_21')));

    // Paso 2: pedidos activos sin entregar del cliente (con modalidad de HOY, factura y descuento, sin preseleccionar cambio)
    expect(find.text('¿Qué pedido?'), findsOneWidget);
    expect(find.text('Pedido SO-701'), findsOneWidget);
    expect(find.text('Factura FAC-901'), findsOneWidget);
    expect(find.text('Pedido SO-702'), findsOneWidget);
    expect(find.text('Sin facturar aún'), findsOneWidget);
    expect(find.textContaining('En ruta · Pedro Ruta'), findsOneWidget);

    // Abrir pedido en ruta (702): NO viene preseleccionado ningún modo; al elegir Retiro por oficina aparece la alerta ámbar
    await _tocar(tester, find.byKey(const ValueKey('ret_pedido_702')));
    expect(find.text('¿A qué modalidad quieres cambiarlo?'), findsOneWidget);
    expect(find.byKey(const ValueKey('ret_aviso_en_ruta')), findsNothing, reason: 'aún no ha seleccionado cambiar a oficina');
    await _tocar(tester, find.byKey(const ValueKey('ret_modo_oficina')));
    expect(find.byKey(const ValueKey('ret_aviso_en_ruta')), findsOneWidget);
    expect(find.textContaining('regresará a Predespacho'), findsOneWidget);

    // Volver y abrir el pedido facturado en oficina (701)
    await _tocar(tester, find.byKey(const ValueKey('ret_atras')));
    await _tocar(tester, find.byKey(const ValueKey('ret_pedido_701')));

    // Muestra número de factura, bloque de descuento y producto completo con SKU y descuento por línea
    expect(find.text('FAC-901'), findsOneWidget);
    expect(find.text('Descuento'), findsOneWidget);
    expect(find.text('Aceite 15W40 Mineral'), findsOneWidget);
    expect(find.textContaining('−10 %'), findsOneWidget);
    expect(find.textContaining('AC-1540'), findsOneWidget);

    // Escribir motivo sin haber elegido modalidad deja el botón deshabilitado; tocar la modalidad «Hoy» avisa
    await tester.ensureVisible(find.byKey(const ValueKey('ret_motivo')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ret_motivo')), 'El cliente pidió entrega directa en su galpón.');
    await tester.pump();
    final btnEnviar = find.byKey(const ValueKey('ret_enviar'));
    expect(tester.widget<FilledButton>(btnEnviar).onPressed, isNull, reason: 'debe elegir explícitamente la modalidad nueva');

    await _tocar(tester, find.byKey(const ValueKey('ret_modo_oficina')));
    expect(find.byKey(const ValueKey('ret_aviso_mismo_modo')), findsOneWidget);
    expect(tester.widget<FilledButton>(btnEnviar).onPressed, isNull);

    // Ahora selecciona explícitamente «Contra camión»: aparecen dirección, chofer y ruta, y se habilita enviar
    await _tocar(tester, find.byKey(const ValueKey('ret_modo_entrega')));
    expect(find.byKey(const ValueKey('ret_direccion')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ret_direccion')), 'Zona Industrial Galpón 9');
    await _tocar(tester, find.byKey(const ValueKey('ret_chofer_45')));
    expect(find.text('Ruta #88 (2)'), findsOneWidget);
    expect(tester.widget<FilledButton>(btnEnviar).onPressed, isNotNull);

    await _tocar(tester, btnEnviar);
    expect(find.text('Solicitud enviada'), findsWidgets);

    final post = capturas.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/cambios-retiro-entrega'));
    expect(post.bodyFields['pedido_id'], '701');
    expect(post.bodyFields['modo_nuevo'], 'entrega');
    expect(post.bodyFields['direccion_entrega'], 'Zona Industrial Galpón 9');
    expect(post.bodyFields['chofer_id'], '45');
    expect(post.bodyFields['ruta_id'], '88');
  });

  testWidgets('al procesar en el chat muestra factura, descuento y toda la información del producto; soporta modo oscuro y 1.3x a 360dp', (tester) async {
    _pantallaTelefono(tester, ancho: 1080, dpr: 3); // 360dp de ancho lógico
    Apariencia.instancia.alternar(); // Modo oscuro activo
    addTearDown(() {
      if (Apariencia.instancia.nocturno) Apariencia.instancia.alternar();
    });

    final capturas = <http.Request>[];
    var procesada = false;
    Map<String, dynamic> estadoActual() => {
          'existe': true,
          'subtipo': 'retiro_entrega',
          'estado': procesada ? 'procesada' : 'por_procesar',
          'estado_label': procesada ? 'Procesada' : 'Por procesar',
          'estado_color': procesada ? '#13753c' : '#00286a',
          'estado_fondo': procesada ? '#e7f6ed' : '#e9eff9',
          'descuento': {
            'items': [
              {'clave': 'producto', 'nombre': 'Por producto', 'pct': 10, 'usd': 35.6},
            ],
            'total_pct': 10,
            'total_usd': 35.6,
          },
          'retiro_entrega': {
            'pedido_id': 701,
            'pedido_folio': 'SO-701',
            'facturado': true,
            'factura_id': 901,
            'factura_numero': 'FAC-901',
            'pedido_status': 'verificado',
            'pedido_status_label': 'Verificado',
            'en_ruta': false,
            'modo_antes': 'oficina',
            'modo_antes_label': 'Retiro por oficina',
            'modo_nuevo': 'entrega',
            'modo_nuevo_label': 'Contra camión',
            'direccion_entrega': 'Av. Libertador Galpón 4',
            'chofer_sugerido': 'Carlos Chofer',
            'chofer_sugerido_id': 45,
          },
          'pasos': [
            {'clave': 'solicitada', 't': 'Solicitada', 'hecho': true, 'quien': 'Vendedor QA', 'cuando': '2026-11-23 10:00:00'},
            {'clave': 'direccion', 't': procesada ? 'Procesada por Dirección / Verificación' : 'Procesa Dirección / Verificación', 'hecho': procesada},
          ],
          'acciones': procesada
              ? <Object>[]
              : [
                  {
                    'clave': 'procesar',
                    'etiqueta': 'Procesar',
                    'estilo': 'principal',
                    'pregunta': 'Observación (opcional)',
                    'ayuda': 'Pasa el pedido a Contra camión.',
                    'obligatoria': false,
                    'min': 0,
                    'pide_despacho': true,
                    'direccion_entrega': 'Av. Libertador Galpón 4',
                    'chofer_sugerido_id': 45,
                    'ruta_sugerida_id': 88,
                    'candidatos': [
                      {
                        'id': 45,
                        'nombre': 'Carlos Chofer',
                        'vehiculo': {'nombre': 'NPR', 'placa': 'A12BC3D'},
                        'rutas': [
                          {'id': 88, 'se_puede_sumar': true},
                        ],
                      },
                    ],
                  },
                ],
        };

    final snap = {
      'formato': 'cambio_negociacion',
      'subtipo': 'retiro_entrega',
      'id': 33,
      ...estadoActual(),
      'motivo': 'Enviar con el camión de la tarde',
      'solicitante': {'id': 9, 'nombre': 'Vendedor QA'},
      'cliente': {'nombre': 'Repuestos El Sol', 'codigo': 'GHM-99'},
      'factura': {
        'id': 901,
        'numero': 'FAC-901',
        'fecha': '2026-11-23 10:00:00',
        'total': 320.5,
        'saldo': 320.5,
        'ubicacion': 'GHM OIL',
        'descuento': estadoActual()['descuento'],
        'lineas': [
          {
            'producto': 'Aceite 15W40 Mineral',
            'sku': 'AC-1540',
            'imagen': null,
            'cantidad': 4,
            'precio': 80.125,
            'precio_lista': 89.0,
            'descuento_pct': 10,
            'subtotal': 320.5,
          },
        ],
        'mas_lineas': 0,
      },
    };

    final api = Api(cliente: MockClient((r) async {
      capturas.add(r);
      if (r.url.path.endsWith('/cambios-negociacion/api/estados')) {
        return respuestaJson({
          'ok': true,
          'estados': {'33': estadoActual()},
        });
      }
      if (r.url.path.endsWith('/cambios-negociacion/api/33/factura')) {
        return respuestaJson({
          'ok': true,
          'factura': {
            'cliente': 'Repuestos El Sol',
            'numero': 'FAC-901',
            'total': 320.5,
            'saldo': 320.5,
            'ubicacion': 'GHM OIL',
            'descuento': estadoActual()['descuento'],
            'lineas': snap['factura'] is Map ? (snap['factura'] as Map)['lineas'] : <Object>[],
            'mas_lineas': 0,
          },
          'solicitud': snap,
        });
      }
      if (r.url.path.endsWith('/cambios-negociacion/33/procesar')) {
        procesada = true;
        return respuestaJson({'ok': true, 'msg': 'Procesada y en ruta.', 'estado': estadoActual()});
      }
      return respuestaJson({'ok': false}, 404);
    }));

    final ficha = FichaAccion(clave: 'cambio_retiro_entrega', entidadTipo: 'cambio_negociacion', entidadId: 33, snapshot: snap);

    await tester.pumpWidget(MaterialApp(
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 10, miId: 1)),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Cambio de retiro y entrega #33'), findsOneWidget);
    expect(find.textContaining('Factura FAC-901'), findsOneWidget);
    expect(find.text('Descuento'), findsOneWidget);

    // Al tocar «Procesar», la hoja muestra la factura, el descuento y los productos completos con SKU y % de descuento
    await _tocar(tester, find.byKey(const ValueKey('neg_accion_procesar')));
    expect(find.byKey(const ValueKey('neg_nota_direccion')), findsOneWidget);
    expect(find.textContaining('AC-1540'), findsOneWidget);
    await _tocar(tester, find.byKey(const ValueKey('neg_nota_si')));

    final procReq = capturas.lastWhere((r) => r.url.path.endsWith('/33/procesar'));
    expect(procReq.bodyFields['chofer_id'], '45');
    expect(procReq.bodyFields['direccion_entrega'], 'Av. Libertador Galpón 4');
    expect(find.text('Procesada'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
