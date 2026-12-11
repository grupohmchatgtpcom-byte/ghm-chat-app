import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/cuadrar_caja.dart';
import 'package:chat_ghm/pantallas/mi_cierre_caja.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _estadoInicial({
  List<Map<String, dynamic>> devueltos = const [],
  List<Map<String, dynamic>> abiertos = const [],
  List<Map<String, dynamic>> elegibles = const [
    {'id': 11, 'nombre': 'DALE MOTORS', 'numero': 1, 'monto': 84.12, 'facturado': 84.12, 'contado': 84.12, 'credito': 0, 'vacia': false, 'en_cierre': null},
  ],
  List<Map<String, dynamic>> recientes = const [],
}) =>
    {
      'success': true,
      'hoy': '2026-11-26',
      'fecha': '2026-11-26',
      'min_fecha': '2026-10-01',
      'dia_firmado': false,
      'dia_firmado_msg': '',
      'puede_crear': true,
      'por_otro': false,
      'dueno': {'id': 103, 'nombre': 'ANDREA MOTORS', 'maneja_cierre': true, 'mensaje_no_maneja': ''},
      'usuarios': const [],
      'devueltos': devueltos,
      'abiertos': abiertos,
      'elegibles': elegibles,
      'recientes': recientes,
    };

Map<String, dynamic> _detalleCierreSinGuardar() => {
      'success': true,
      'cierre': {
        'id': 901,
        'fecha': '26/11/2026',
        'fecha_iso': '2026-11-26',
        'dia': 'jue',
        'cajero': 'ANDREA MOTORS',
        'tiendas': 'DALE MOTORS',
        'estado': 'Incompleto',
        'estado_clave': 'incompleto',
        'pasos': [
          {'clave': 'cerrada', 'etiqueta': 'Cerrada', 'estado': 'actual'},
          {'clave': 'recibida', 'etiqueta': 'Recibida', 'estado': 'pendiente'},
          {'clave': 'verificada', 'etiqueta': 'Verificada', 'estado': 'pendiente'},
        ],
        'completo': false,
        'recibido': false,
        'verificado': false,
        'devuelto': false,
        'puede_cuadrar': false,
        'operaciones': '0,00',
        'total': '0,00',
        'diferencia': '0,00',
        'color': 'ok',
        'devolucion_activa': null,
        'historial': const [],
        'cajas': [
          {
            'location_id': 11,
            'tienda': 'DALE MOTORS',
            'guardada': false,
            'puede_guardar': true,
            'bloqueo': null,
            'formulario': {
              'campos_envio': {
                'cierre_id': 901,
                'location_id': 11,
                'fecha': '2026-11-26',
                'tasa': 50.0,
                'tasa_usdt': 55.0,
                'monto_operaciones': 100.0,
                'dolares': 0.0,
                'vuelto_entregado': 0.0,
                'reembolsos_usd': 0.0,
                'reembolsos_bs': 0.0,
                'faltante_devolucion': 0.0,
                'anticipo': 0.0,
                'binance_usd': 0.0,
                'cashea_usd': 0.0,
                'zelle_usd': 0.0,
                'banesco_usd': 0.0,
                'bs_efectivo': 0.0,
                'transferencia_bs': 2500.0,
                'pago_movil_bs': 0.0,
                'punto_bs': 0.0,
                'biopago_bs': 0.0,
                'banesco_rey_bs': 0.0,
                'banca_amiga_bs': 0.0,
                'transferencia_banesco_bs': 2500.0,
                'sobrante_tasa': 0.0,
                'tasas_metodo': {'bank_transfer': 50.0},
                'vueltos_bs': {'cash': 0.0},
                'puntos': [
                  {'punto_venta_id': 4, 'nombre': 'TESORO', 'monto_bs': 0.0},
                ],
              },
              'bancos_propios': {
                'banesco_rey_bs': 'Transferencia Banesco El Rey',
                'banca_amiga_bs': 'Transferencia Banca Amiga',
                'transferencia_banesco_bs': 'Transferencia Banesco',
              },
              'preview': {
                'sin_comision': {'total': 100.0, 'comision_bs': 0.0},
                'con_comision': {'total': 99.85, 'comision_bs': 7.5},
              },
              'facturado': {
                'facturado_n': 2,
                'facturado_usd': 100.0,
                'contado_usd': 100.0,
                'abonado_n': 0,
                'abonado_usd': 0.0,
                'credito_n': 0,
                'credito_usd': 0.0,
              },
              'soportes_definicion': [
                {
                  'clave': 'transferencia',
                  'input_name': 'soporte_transferencia[]',
                  'etiqueta': 'Transferencia / Pago móvil',
                  'monto': 2500.0,
                  'moneda': 'Bs',
                  'obligatorio': true,
                  'maximo': 5,
                },
              ],
            },
          },
        ],
      },
    };

void main() {
  tearDown(() {
    elegirSoportesCierreDePrueba = null;
    elegirSoportesCuadreDePrueba = null;
  });

  Future<void> esperar(WidgetTester tester, bool Function() listo) async {
    for (var i = 0; i < 100 && !listo(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  test('cierre_tienda está registrada en herramientasNativas y herramientasDeGrupo', () {
    expect(herramientasNativas, contains('cierre_tienda'));
    expect(
      herramientasDeGrupo.any((h) => h.$1 == 'cierre_tienda' && h.$2 == '🏪' && h.$3 == 'Cerrar mi caja'),
      isTrue,
    );
  });

  testWidgets('MiCierreCajaPantalla preselecciona 1 caja libre, inicia cierre, aplica comisión 0,3 % y envía multipart', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    late Directory tmp;
    tmp = Directory.systemTemp.createTempSync('mi_cierre_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException catch (_) {
        // Directorio temporal bloqueado en Windows.
      }
    });
    final img = File('${tmp.path}/transf.jpg')..writeAsBytesSync(utf8.encode('FAKEJPEG'));
    elegirSoportesCierreDePrueba = (clave, disp) async => [(archivo: img, nombre: 'transf.jpg', tipo: 'image/jpeg')];

    var guardada = false;
    String? cuerpoStore;
    final peticiones = <String>[];
    final api = Api(
      cliente: MockClient((r) async {
        peticiones.add('${r.method} ${r.url.path}');
        if (r.url.path.endsWith('/caja-tienda/mi-cierre/estado')) {
          return respuestaJson(_estadoInicial(
            abiertos: [
              {'id': 880, 'fecha': '25/11/2026', 'fecha_iso': '2026-11-25', 'cajero': 'ANDREA', 'tiendas': 'Sede 2', 'faltan_n': 1, 'total_cajas': 1},
            ],
          ));
        }
        if (r.url.path.endsWith('/caja-tienda/mi-cierre/iniciar')) {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          expect(body['cajas'], [11]);
          return respuestaJson({'success': true, 'cierre_id': 901, 'reutilizado': false});
        }
        if (r.url.path.endsWith('/caja-tienda/mi-cierre/cierre/901')) {
          if (!guardada) return respuestaJson(_detalleCierreSinGuardar());
          return respuestaJson({
            'success': true,
            'cierre': {
              'id': 901,
              'fecha': '26/11/2026',
              'dia': 'jue',
              'cajero': 'ANDREA MOTORS',
              'tiendas': 'DALE MOTORS',
              'estado': 'Cerrada · por recibir',
              'cajas': [
                {'location_id': 11, 'tienda': 'DALE MOTORS', 'guardada': true, 'operaciones': '100,00', 'total': '99,85', 'diferencia': '-0,15', 'color': 'aviso', 'campos': [], 'soportes': []},
              ],
            },
          });
        }
        if (r.url.path.endsWith('/caja-tienda') && r.method == 'POST') {
          cuerpoStore = r.body;
          guardada = true;
          return respuestaJson({'success': true, 'msg': 'Caja guardada.'});
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: MiCierreCajaPantalla(api: api, conv: 10)));
    await tester.pumpAndSettle();

    expect(find.text('Continuar cierre →'), findsOneWidget);
    expect(find.text('Empezar cierre de caja (1) →'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('btn_iniciar_mi_cierre')));
    await tester.tap(find.byKey(const ValueKey('btn_iniciar_mi_cierre')));
    await tester.pumpAndSettle();

    // Pantalla detalle con banco propio dinámico y toggle 0,3 %
    expect(find.text('Transferencia Banesco Bs'), findsOneWidget);
    expect(find.text('\$ 100,00'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('seg_comision_mi_cierre')));
    await tester.tap(find.text('Sí'));
    await tester.pumpAndSettle();
    expect(find.text('\$ 99,85'), findsWidgets);

    // Validación si falta soporte obligatorio
    await tester.tap(find.byKey(const ValueKey('btn_guardar_cerrar_caja')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Falta subir el soporte de Transferencia / Pago móvil'), findsOneWidget);
    expect(guardada, isFalse);

    // Subir soporte y guardar
    await tester.ensureVisible(find.byKey(const ValueKey('btn_subir_soporte_transferencia')));
    await tester.tap(find.byKey(const ValueKey('btn_subir_soporte_transferencia')));
    await tester.pumpAndSettle();
    expect(find.text('✓ Listo (1)'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('inp_obs_mi_cierre')));
    await tester.enterText(find.byKey(const ValueKey('inp_obs_mi_cierre')), 'Todo OK');
    await tester.tap(find.byKey(const ValueKey('btn_guardar_cerrar_caja')));
    await esperar(tester, () => guardada);
    await tester.pumpAndSettle();

    expect(guardada, isTrue);
    expect(cuerpoStore, contains('name="tasas_metodo[bank_transfer]"'));
    expect(cuerpoStore, contains('name="puntos[0][nombre]"'));
    expect(cuerpoStore, contains('name="aplica_comision"'));
    expect(cuerpoStore, contains('name="soporte_transferencia[]"; filename="transf.jpg"'));
  });

  testWidgets('CuadrarCajaPantalla premarca rechazado, edita venta y envia cierre corregido', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    late Directory tmp;
    tmp = Directory.systemTemp.createTempSync('cuadrar_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException catch (_) {
        // Directorio temporal bloqueado en Windows.
      }
    });
    final img = File('${tmp.path}/nuevo_sop.jpg')..writeAsBytesSync(utf8.encode('FAKEJPEG2'));
    elegirSoportesCuadreDePrueba = (campo, disp) async => [(archivo: img, nombre: 'nuevo_sop.jpg', tipo: 'image/jpeg')];

    Map<String, dynamic>? ventaEnviada;
    String? cuerpoCerrar;
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/caja-tienda/cierres/576/cuadrar/datos')) {
          return respuestaJson({
            'cierre': {'id': 576, 'cajero': 'ANDREA', 'fecha': '25/11/2026', 'tiendas': 'DALE MOTORS'},
            'devolucion': {
              'por': 'Rita',
              'observacion': 'Soporte borroso',
              'items': ['Soporte Transferencia rechazado'],
            },
            'ventas': [
              {
                'id': 701,
                'hora': '10:00 am',
                'factura': 'FAC-00701',
                'cliente': 'Taller Central',
                'tienda': 'DALE MOTORS',
                'total': 50.0,
                'estado': 'paid',
                'pagos': [
                  {'metodo': 'Efectivo', 'usd': 50.0, 'bs': null, 'tasa': null, 'otro_cierre': false},
                ],
              },
            ],
            'cajas': [
              {
                'id': 91,
                'tienda': 'DALE MOTORS',
                'numero': 1,
                'devuelta': true,
                'color': 'ok',
                'columnas': [
                  {'clave': 'monto_operaciones', 'etiqueta': r'Operac. $', 'moneda': r'$', 'antes': 50.0, 'ahora': 50.0},
                  {'clave': 'total_calculado', 'etiqueta': r'Total $', 'moneda': r'$', 'antes': 50.0, 'ahora': 50.0},
                  {'clave': 'diferencia', 'etiqueta': r'Dif. $', 'moneda': r'$', 'antes': 0.0, 'ahora': 0.0},
                ],
                'soportes': [
                  {
                    'campo': 'soporte_transferencia',
                    'quitar': 'quitar_soporte_transferencia',
                    'etiqueta': 'Transferencia / Pago móvil',
                    'estado': 'rechazado',
                    'multiple': true,
                    'maximo': 5,
                    'hace_falta': true,
                    'archivos': [
                      {'nombre': 'viejo_borroso.jpg', 'url': '/uploads/caja_tienda_soportes/viejo_borroso.jpg', 'pdf': false, 'rechazado': true},
                    ],
                  },
                ],
              },
            ],
          });
        }
        if (r.url.path.endsWith('/caja-tienda/cierres/576/cuadrar/ventas/701') && r.method == 'GET') {
          return respuestaJson({
            'venta': {'id': 701, 'invoice_no': 'FAC-00701', 'final_total': 50.0},
            'lineas': [
              {'id': 8801, 'producto': 'Aceite 20W50', 'cantidad': 2, 'precio': 25.0, 'editable': false},
            ],
            'pagos': [
              {'id': 9901, 'method': 'cash', 'amount': 50.0, 'monto_bs': null, 'tasa_aplicada': null, 'punto_venta_id': null, 'referencia': '', 'is_return': 0, 'bloqueado': false, 'motivo': null},
            ],
            'metodos': {'cash': r'Efectivo $', 'bank_transfer': 'Transferencia Bs'},
            'metodos_bs': ['bank_transfer'],
            'con_referencia': ['bank_transfer'],
            'referencia_letras': const [],
            'tasa': 50.0,
            'puntos': const [],
            'solo_pagos': true,
            'huella': 'abc123',
          });
        }
        if (r.url.path.endsWith('/caja-tienda/cierres/576/cuadrar/ventas/701') && r.method == 'POST') {
          ventaEnviada = jsonDecode(r.body) as Map<String, dynamic>;
          return respuestaJson({'success': true, 'msg': 'Venta cuadrada.'});
        }
        if (r.url.path.endsWith('/caja-tienda/cierres/576/cuadrar/cerrar') && r.method == 'POST') {
          cuerpoCerrar = r.body;
          return respuestaJson({'success': true, 'msg': 'Cierre #576 cerrado otra vez.'});
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: CuadrarCajaPantalla(api: api, cierreId: 576)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Soporte borroso'), findsOneWidget);
    expect(find.text('FAC-00701'), findsOneWidget);

    // Editar pagos de la venta
    await tester.tap(find.byKey(const ValueKey('btn_editar_venta_701')));
    await tester.pumpAndSettle();
    expect(find.text('Factura FAC-00701'), findsOneWidget);
    expect(find.text('Cuadra exacto ✓'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('btn_guardar_venta_cuadre')));
    await tester.pumpAndSettle();
    expect(ventaEnviada, isNotNull);
    expect(ventaEnviada!['huella'], 'abc123');

    // Al volver sin subir reemplazo del soporte requerido (porque viejo_borroso.jpg viene pre-marcado para quitar)
    await tester.tap(find.byKey(const ValueKey('btn_cerrar_caja_corregida')));
    await tester.pumpAndSettle();
    expect(find.text('Falta el comprobante de Transferencia / Pago móvil.'), findsOneWidget);
    expect(cuerpoCerrar, isNull);

    // Subir soporte nuevo y cerrar caja corregida
    const inpName = 'cajas[91][soporte_transferencia][]';
    await tester.ensureVisible(find.byKey(const ValueKey('btn_subir_$inpName')));
    await tester.tap(find.byKey(const ValueKey('btn_subir_$inpName')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('btn_cerrar_caja_corregida')));
    await esperar(tester, () => cuerpoCerrar != null);
    await tester.pumpAndSettle();

    expect(cuerpoCerrar, isNotNull);
    expect(cuerpoCerrar, contains('name="cajas[91][quitar_soporte_transferencia][0]"'));
    expect(cuerpoCerrar, contains('viejo_borroso.jpg'));
    expect(cuerpoCerrar, contains('name="cajas[91][soporte_transferencia][]"; filename="nuevo_sop.jpg"'));
  });

  testWidgets('DetalleMiCierrePantalla muestra el apartado propio de Vuelto por API Banesco', (tester) async {
    final det = _detalleCierreSinGuardar();
    final caja = ((det['cierre'] as Map)['cajas'] as List).first as Map;
    final campos = ((caja['formulario'] as Map)['campos_envio'] as Map);
    campos['vueltos_bs'] = {'pago_movil_banesco_bs': 500.0};

    final api = Api(
      cliente: MockClient((r) async => respuestaJson(det)),
    );
    await tester.pumpWidget(MaterialApp(home: DetalleMiCierrePantalla(api: api, cierreId: 901)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mi_cierre_vuelto_api_banesco')), findsOneWidget);
    expect(find.text('🏦 Vuelto por API Banesco (Pago Móvil)'), findsOneWidget);
    expect(find.text('-Bs 500,00'), findsOneWidget);
    expect(find.text(r'≈ -$ 10,00 (BCV)'), findsOneWidget);
  });
}
