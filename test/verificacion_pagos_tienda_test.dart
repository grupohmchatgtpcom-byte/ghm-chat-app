import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/pos_cobro.dart';
import 'package:chat_ghm/pantallas/verificacion_pagos_tienda.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _snapshotVpt({
  int id = 42,
  String estado = 'pendiente',
  int paso = 1,
}) =>
    {
      'id': id,
      'folio': 'VPT-$id',
      'origen': 'pos',
      'estado': estado,
      'estado_label': switch (estado) {
        'verificado' => 'Pago verificado',
        'procesado' => 'Pago procesado',
        'rechazado' => 'Pago rechazado',
        _ => 'Pendiente de verificación',
      },
      'paso': paso,
      'tienda_nombre': 'EL REY AUTO MOTORS, VI C.A.',
      'invoice_no': '133500',
      'cliente_nombre': 'INVERSIONES GUARITOS C.A.',
      'metodo_pago': 'custom_pay_8',
      'metodo_label': 'Transferencia Banesco El Rey',
      'banco_nombre': 'Banesco El Rey',
      'referencia': '984512',
      'monto_usd': 125.50,
      'monto_bs': 6275.00,
      'tasa': 50.00,
      'factura_total_usd': 125.50,
      'fecha_pago_corta': '16/12/2026',
      'creado_por': 'Cajera El Rey',
      'creado_en': '16/12/2026 10:15 a. m.',
      'verificado_por': estado == 'pendiente' ? null : 'Fabiola',
      'verificado_en': estado == 'pendiente' ? null : '16/12/2026 10:22 a. m.',
      'nota_verificacion': estado == 'rechazado' ? 'Referencia no aparece en banco' : (estado != 'pendiente' ? 'Confirmado en Banesco' : null),
      'procesado_por': estado == 'procesado' ? 'Administración' : null,
      'procesado_en': estado == 'procesado' ? '16/12/2026 10:30 a. m.' : null,
      'nota_procesado': estado == 'procesado' ? 'Conciliado en cierre' : null,
      'soportes': [
        {
          'nombre': 'comprobante_banesco.pdf',
          'url': '/uploads/verificacion_pagos_tienda/vpt_1.pdf',
          'preview_url': '/uploads/verificacion_pagos_tienda/vpt_1.preview.jpg',
          'es_pdf': true,
        },
        {
          'nombre': 'captura_2.jpg',
          'url': '/uploads/verificacion_pagos_tienda/vpt_2.jpg',
          'preview_url': '/uploads/verificacion_pagos_tienda/vpt_2.jpg',
          'es_pdf': false,
        },
      ],
    };

void main() {
  group('1. Retiro de herramienta manual verificacion_pago_tienda del menú +', () {
    test('no aparece en herramientasNativas ni en herramientasDeGrupo y se filtra si llega del servidor', () {
      expect(herramientasNativas.contains('verificacion_pago_tienda'), isFalse);
      expect(herramientasDeGrupo.any((h) => h.$1 == 'verificacion_pago_tienda'), isFalse);

      final delServidor = HerramientasDelChat.fromJson({
        'admin_todas': true,
        'aviso_fuera': 'No está en este grupo',
        'extensiones': [
          {'clave': 'pos', 'titulo': 'POS (vender)', 'en_chat': true},
          {'clave': 'verificacion_pago_tienda', 'titulo': 'Verificación manual retirada', 'en_chat': true},
          {'clave': 'deuda_colaborador', 'titulo': 'Deuda de colaborador', 'en_chat': false},
        ],
      });

      expect(delServidor.lista.map((e) => e['clave']).toList(), equals(['pos', 'deuda_colaborador']));
    });
  });

  group('2. POS — Comprobantes obligatorios SOLO en custom_pay_8 (Transferencia Banesco El Rey)', () {
    test('exige 1..3 comprobantes exclusivamente en custom_pay_8 de venta contado y serializa comprobantes_vpt', () async {
      var subidas = 0;
      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/pos/verificacion-pagos-tienda/subir-comprobante')) {
            subidas++;
            final esPdf = subidas == 2;
            return http.Response(
              jsonEncode({
                'ok': true,
                'ruta': esPdf
                    ? 'uploads/verificacion_pagos_tienda/comp_$subidas.pdf'
                    : 'uploads/verificacion_pagos_tienda/comp_$subidas.jpg',
                'nombre': esPdf ? 'recibo_$subidas.pdf' : 'foto_$subidas.jpg',
                'mime': esPdf ? 'application/pdf' : 'image/jpeg',
                'es_pdf': esPdf,
                'url': 'https://sistema.grupohmvenezuela.com/uploads/verificacion_pagos_tienda/comp_$subidas.${esPdf ? 'pdf' : 'jpg'}',
                'preview_url': 'https://sistema.grupohmvenezuela.com/uploads/verificacion_pagos_tienda/comp_$subidas.preview.jpg',
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'total': 100.0,
              'lineas': [
                {'variation_id': 10, 'total': 100.0, 'precio': 100.0}
              ],
              'descuentos': {'modo': 'ninguno'},
              'descuento': {'pct': 0},
              'cobro': {
                'total': 100.0,
                'pagado': 100.0,
                'faltante': 0.0,
                'sobrante': 0.0,
                'estado': 'exacto',
                'tasa': 50.0,
                'bloqueos': <String>[],
                'avisos': <String>[],
                'metodos': [
                  {'clave': 'cash', 'nombre': 'Efectivo USD', 'en_bs': false},
                  {'clave': 'custom_pay_1', 'nombre': 'Pago móvil', 'en_bs': true, 'campo': 'transaction_no_1', 'campo_nombre': 'Referencia del banco'},
                  {
                    'clave': 'custom_pay_8',
                    'nombre': 'Transferencia Banesco El Rey',
                    'en_bs': true,
                    'campo': 'transaction_no_8',
                    'campo_nombre': 'Referencia del banco',
                    'referencia_obligatoria': true,
                    'pide_comprobantes_vpt': true,
                  },
                ],
                'pagos': <Map<String, dynamic>>[],
                'puede': {'ver_bs': true},
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      )..token = 'tok-test';

      final pos = PosEstado(api: api, tipo: 'venta', espera: const Duration(milliseconds: 10));
      pos.ubicacion = 3;
      pos.cliente = {'id': 9, 'text': 'Cliente Contado'};

      // Efectivo y Pago móvil NO piden comprobantes Banesco El Rey
      final pCash = PagoPos('cash', monto: 50);
      final pMovil = PagoPos('custom_pay_1', monto: 2500);
      pos.pagos.addAll([pCash, pMovil]);
      expect(pos.pideComprobantesBanescoRey(pCash), isFalse);
      expect(pos.pideComprobantesBanescoRey(pMovil), isFalse);
      expect(pos.bloqueosComprobantesVpt(), isEmpty);
      expect(pCash.paraServidor().containsKey('comprobantes_vpt'), isFalse);

      // Al agregar custom_pay_8 con monto > 0 en venta de contado, exige al menos 1 comprobante
      final pRey = PagoPos('custom_pay_8', monto: 5000)..referencia = '778899';
      pos.pagos.add(pRey);
      expect(pos.pideComprobantesBanescoRey(pRey), isTrue);
      expect(pos.bloqueosComprobantesVpt(), isNotEmpty);

      // Si la venta fuera a crédito, NO exige comprobantes
      pos.condicion = 'credito';
      expect(pos.pideComprobantesBanescoRey(pRey), isFalse);
      expect(pos.bloqueosComprobantesVpt(), isEmpty);
      pos.condicion = 'contado';

      // Subimos 1 foto + 1 PDF (combinados)
      final dirTmp = await Directory.systemTemp.createTemp('vpt_pos_test_');
      addTearDown(() async {
        if (await dirTmp.exists()) await dirTmp.delete(recursive: true);
      });
      final archFoto = File('${dirTmp.path}/comp1.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6, 7, 8]);
      final archPdf = File('${dirTmp.path}/comp2.pdf')..writeAsBytesSync(utf8.encode('%PDF-1.4 mock'));

      expect(await pos.subirComprobanteBanescoRey(pRey, archFoto, nombreOriginal: 'comp1.jpg'), isTrue);
      expect(await pos.subirComprobanteBanescoRey(pRey, archPdf, nombreOriginal: 'comp2.pdf'), isTrue);
      expect(pRey.comprobantesVpt.length, 2);
      expect(pos.bloqueosComprobantesVpt(), isEmpty);

      final serializado = pRey.paraServidor();
      expect(serializado['metodo'], 'custom_pay_8');
      expect(serializado['referencia'], '778899');
      final comps = serializado['comprobantes_vpt'] as List;
      expect(comps.length, 2);
      expect((comps[0] as Map)['es_pdf'], isFalse);
      expect((comps[1] as Map)['es_pdf'], isTrue);

      // Subir un 3ro funciona, pero un 4to respeta el tope máximo de 3
      expect(await pos.subirComprobanteBanescoRey(pRey, archFoto, nombreOriginal: 'comp3.jpg'), isTrue);
      expect(pRey.comprobantesVpt.length, 3);
      expect(await pos.subirComprobanteBanescoRey(pRey, archFoto, nombreOriginal: 'comp4.jpg'), isFalse);
      expect(pRey.comprobantesVpt.length, 3);

      // Cambiar de método limpia los comprobantes de esa fila
      pos.carrito = {
        'cobro': {
          'total': 100.0,
          'faltante': 0.0,
          'metodos': [
            {'clave': 'cash', 'nombre': 'Efectivo USD', 'en_bs': false},
            {'clave': 'custom_pay_8', 'nombre': 'Transferencia Banesco El Rey', 'en_bs': true},
          ],
        },
      };
      pos.cambiarMetodo(pRey, 'cash');
      expect(pRey.comprobantesVpt, isEmpty);
    });

    testWidgets('PosCobroPantalla muestra el selector de comprobantes SOLO en custom_pay_8', (tester) async {
      final api = Api(
        cliente: MockClient((_) async => http.Response(jsonEncode({'success': true}), 200)),
      )..token = 'tok-test';

      final pos = PosEstado(api: api, tipo: 'venta');
      pos.ubicacion = 3;
      pos.cliente = {'id': 9, 'text': 'Cliente'};
      pos.carrito = {
        'total': 80.0,
        'cobro': {
          'total': 80.0,
          'pagado': 80.0,
          'faltante': 0.0,
          'sobrante': 0.0,
          'estado': 'exacto',
          'tasa': 50.0,
          'bloqueos': <String>[],
          'avisos': <String>[],
          'puede': {'ver_bs': true},
          'metodos': [
            {'clave': 'custom_pay_1', 'nombre': 'Pago móvil', 'en_bs': true, 'campo': 'transaction_no_1', 'campo_nombre': 'Referencia del banco'},
            {
              'clave': 'custom_pay_8',
              'nombre': 'Transferencia Banesco El Rey',
              'en_bs': true,
              'campo': 'transaction_no_8',
              'campo_nombre': 'Referencia del banco',
              'referencia_obligatoria': true,
            },
          ],
          'pagos': [
            {'indice': 0, 'metodo': 'custom_pay_1', 'monto': 1000.0, 'usd': 20.0, 'en_bs': true, 'tasa': 50.0},
            {'indice': 1, 'metodo': 'custom_pay_8', 'monto': 3000.0, 'usd': 60.0, 'en_bs': true, 'tasa': 50.0},
          ],
        },
      };
      pos.pagos.add(PagoPos('custom_pay_1', monto: 1000));
      pos.pagos.add(PagoPos('custom_pay_8', monto: 3000));

      await tester.pumpWidget(MaterialApp(home: PosCobroPantalla(estado: pos, color: const Color(0xFF0284C7))));
      await tester.pump();

      // Solo existe 1 botón de adjuntar comprobante (el de custom_pay_8), no en custom_pay_1
      expect(find.byKey(const ValueKey('cobro_banesco_rey_adjuntar')), findsOneWidget);
      expect(find.byKey(const ValueKey('cobro_banesco_rey_referencia')), findsOneWidget);
    });
  });

  group('3. Ficha interactiva en chat (verificacion_pago_tienda) y flujo de 3 pasos', () {
    testWidgets('renderiza 3 pasos, comprobante grande + botón PDF original, y Verificar -> Procesar pago', (tester) async {
      var estadoActual = 'pendiente';
      var pasoActual = 1;
      String? ultimaAccion;

      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/verificacion-pagos-tienda/estado')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'puede_verificar': true,
                'items': {
                  '42': _snapshotVpt(id: 42, estado: estadoActual, paso: pasoActual),
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/mi-panel/verificacion-pagos-tienda/42/resolver')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            ultimaAccion = body['accion'] as String?;
            if (ultimaAccion == 'verificar') {
              estadoActual = 'verificado';
              pasoActual = 2;
            } else if (ultimaAccion == 'procesar') {
              estadoActual = 'procesado';
              pasoActual = 3;
            }
            return http.Response(
              jsonEncode({
                'ok': true,
                'mensaje': 'Actualizado',
                'solicitud': _snapshotVpt(id: 42, estado: estadoActual, paso: pasoActual),
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      )..token = 'tok-admin';

      final ficha = FichaAccion(
        clave: 'verificacion_pago_tienda',
        entidadTipo: 'verificacion_pago_tienda',
        entidadId: 42,
        snapshot: _snapshotVpt(id: 42, estado: 'pendiente', paso: 1),
      );
      expect(tipoDeFicha(ficha), TipoFicha.verificacionPagoTienda);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TarjetaFicha(
                ficha: ficha,
                contexto: ContextoFicha(api: api, mensajeId: 900, conv: 315),
              ),
            ),
          ),
        ),
      );
      // Dispara el timer de 160ms de sincronización en vivo
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump();

      expect(find.text('Enviado'), findsOneWidget);
      expect(find.text('Verificado'), findsOneWidget);
      expect(find.text('Procesado'), findsOneWidget);
      expect(find.textContaining('📄 Abrir PDF original'), findsOneWidget);
      expect(find.text('📊 Abrir'), findsOneWidget);
      expect(find.text('🧾 Ver factura'), findsOneWidget);
      expect(find.byKey(const ValueKey('vpt_ficha_verificar_42')), findsOneWidget);
      expect(find.byKey(const ValueKey('vpt_ficha_rechazar_42')), findsOneWidget);

      // Paso 1 -> Paso 2: Verificar
      await tester.ensureVisible(find.byKey(const ValueKey('vpt_ficha_verificar_42')));
      await tester.tap(find.byKey(const ValueKey('vpt_ficha_verificar_42')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('vpt_resolver_confirmar_verificar')));
      await tester.pumpAndSettle();

      expect(ultimaAccion, 'verificar');
      expect(find.byKey(const ValueKey('vpt_ficha_procesar_42')), findsOneWidget);

      // Paso 2 -> Paso 3: Procesar pago
      await tester.ensureVisible(find.byKey(const ValueKey('vpt_ficha_procesar_42')));
      await tester.tap(find.byKey(const ValueKey('vpt_ficha_procesar_42')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('vpt_resolver_confirmar_procesar')));
      await tester.pumpAndSettle();

      expect(ultimaAccion, 'procesar');
      expect(find.textContaining('Procesado por Administración'), findsOneWidget);
    });
  });

  group('4. Dashboard nativo, MiPanel y Detalle con productos, impuestos y pagos POS', () {
    test('MiPanel parsea verificacion_pagos_tienda y su resumen', () {
      final panel = MiPanel.fromJson({
        'ok': true,
        'datos': {
          'secciones': {'verificacion_pagos_tienda': true},
          'pedidos': <dynamic>[],
          'solicitudes': <dynamic>[],
          'presupuestos': <dynamic>[],
          'descuentos': <dynamic>[],
        },
        'verificacion_pagos_tienda_resumen': {
          'pendientes': 3,
          'pendientes_usd': 410.25,
          'pendientes_txt': r'$410,25',
          'verificados': 1,
          'procesados': 8,
          'total': 12,
        },
      });

      expect(panel.secciones['verificacion_pagos_tienda'], isTrue);
      expect(panel.verificacionPagosTiendaResumen?['pendientes'], 3);
      expect(panel.verificacionPagosTiendaResumen?['pendientes_txt'], r'$410,25');
    });

    testWidgets('VerificacionPagosTiendaPantalla entra directo al detalle con productos, IVA y pagos POS', (tester) async {
      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/mi-panel/verificacion-pagos-tienda/42/detalle')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'puede_verificar': true,
                'solicitud': _snapshotVpt(id: 42, estado: 'pendiente', paso: 1),
                'factura': {
                  'encontrada': true,
                  'invoice_no': '133500',
                  'total_items': 2,
                  'total_unidades': 3,
                  'hubo_impuesto': true,
                  'impuesto_nombre': 'IVA 16%',
                  'impuesto_pct': 16,
                  'impuesto_total_usd': 17.31,
                  'subtotal_usd': 113.19,
                  'descuento_usd': 5.00,
                  'envio_usd': 0.0,
                  'total_factura_usd': 125.50,
                  'total_factura_bs': 6275.00,
                  'total_pagado_usd': 125.50,
                  'saldo_pendiente_usd': 0.0,
                  'notas_venta': 'Entrega inmediata en mostrador',
                  'productos': [
                    {
                      'nombre': 'ACEITE 15W40 MINERAL MOGULLF',
                      'sku': '2228',
                      'variacion': '920ml',
                      'cantidad': 2,
                      'unidad': 'Pc(s)',
                      'precio_unit_usd': 40.0,
                      'precio_inc_tax_usd': 46.4,
                      'descuento_usd': 5.0,
                      'impuesto_usd': 12.8,
                      'subtotal_usd': 87.80,
                    },
                    {
                      'nombre': 'FILTRO DE ACEITE PH-8A',
                      'sku': '1099',
                      'variacion': '',
                      'cantidad': 1,
                      'unidad': 'Pc(s)',
                      'precio_unit_usd': 33.19,
                      'precio_inc_tax_usd': 37.70,
                      'descuento_usd': 0.0,
                      'impuesto_usd': 4.51,
                      'subtotal_usd': 37.70,
                    },
                  ],
                  'pagos_factura': [
                    {
                      'metodo': 'custom_pay_8',
                      'metodo_label': 'Transferencia Banesco El Rey',
                      'referencia': '984512',
                      'monto_usd': 125.50,
                      'fecha': '16/12/2026 10:14 a. m.',
                      'nota': 'Bs 6.275,00 (tasa 50,00)',
                    },
                  ],
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      )..token = 'tok-admin';

      await tester.pumpWidget(
        MaterialApp(
          home: VerificacionPagosTiendaPantalla(api: api, verInicialId: 42, folioInicial: 'VPT-42'),
        ),
      );
      await tester.pumpAndSettle();

      // Badge destacado de impuesto arriba + scroll hacia productos, totales y pagos POS
      expect(find.byKey(const ValueKey('vpt_detalle_badge_impuesto')), findsOneWidget);
      expect(find.textContaining('Con impuesto: IVA 16%'), findsOneWidget);
      expect(find.byKey(const ValueKey('vpt_detalle_btn_verificar')), findsOneWidget);
      expect(find.byKey(const ValueKey('vpt_detalle_btn_rechazar')), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -560));
      await tester.pumpAndSettle();

      expect(find.textContaining('ACEITE 15W40 MINERAL MOGULLF'), findsOneWidget);
      expect(find.textContaining('FILTRO DE ACEITE PH-8A'), findsOneWidget);
      expect(find.textContaining('Entrega inmediata en mostrador'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Verificable'), 220, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Verificable'), findsOneWidget);
    });
  });
}
