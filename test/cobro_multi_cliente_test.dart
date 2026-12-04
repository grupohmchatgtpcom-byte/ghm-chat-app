import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cobro.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'fase6_cobro_test.dart' show negociacionJson, tasasJson;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  MockClient servidorMulti({
    List<http.Request>? pedidos,
    Map<String, dynamic>? detalle,
    Map<String, dynamic>? paraEditar,
  }) =>
      MockClient((r) async {
        pedidos?.add(r);
        final accion = r.url.queryParameters['accion'] ??
            (r.method == 'POST' ? (r.body.contains('name="accion"\r\n\r\neditar') ? 'editar' : 'guardar') : '');
        switch (accion) {
          case 'inicio':
            return respuestaJson({
              'ok': true,
              'hoy': '2026-12-04',
              'minima': '2026-11-27',
              'billetes': [1, 5, 10, 20, 50, 100],
              'bancos': ['Banesco 0134'],
              'ultimo_banco': 'Banesco 0134',
              'tasas': tasasJson(usdt: 45),
              'max_fotos': 5,
              'max_bytes': 5242880,
              'es_cobranza': false,
              'puede_multi_cliente': true,
              'negociacion': negociacionJson,
              'recientes': [
                {'id': 9, 'nombre': 'Inversiones El Tornillo', 'empresa': '', 'rif': 'J-40123456-7', 'telefono': '', 'deuda': 200, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
                {'id': 12, 'nombre': 'Taller Luis', 'empresa': '', 'rif': 'V-10999888-1', 'telefono': '0414', 'deuda': 150, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
              ],
            });
          case 'cliente':
            return respuestaJson({
              'ok': true,
              'clientes': [
                {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                {'id': 12, 'nombre': 'Taller Luis'},
              ],
              'facturas': [
                {'numero': '0001', 'contact_id': 9, 'cliente_nombre': 'Inversiones El Tornillo', 'fecha': '01/12/2026', 'total': 200, 'saldo': 200, 'vence': '2026-12-10', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 200, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'moneda': 'bcv'},
                {'numero': '0002', 'contact_id': 12, 'cliente_nombre': 'Taller Luis', 'fecha': '02/12/2026', 'total': 150, 'saldo': 150, 'vence': '2026-12-12', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 150, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'moneda': 'bcv'},
              ],
              'remanente': {
                'saldo': 80,
                'pendiente': 0,
                'disponible': 80,
                'origen': [],
                'cubre': {'0001': 80},
              },
              'tasa_habitual': 'bcv',
              'tasas': tasasJson(usdt: 45),
              'vendedor': 'Ana Pérez',
              'en_revision': 0,
            });
          case 'revisar':
            return respuestaJson({'ok': true, 'total_usd': 350, 'sobrante': 0, 'vendedor': 'Ana Pérez', 'bloqueos': [], 'avisos': []});
          case 'guardar':
          case 'editar':
            return respuestaJson({
              'ok': true,
              'id': 888,
              'editado': accion == 'editar',
              'ya_estaba': false,
              'mensaje_id': 9001,
              'avisados': 2,
              'ficha': {
                'id': 888,
                'clase': 'cobro',
                'estado': 'registrado',
                'total_usd': 350,
                'cliente': {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                'clientes': [
                  {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                  {'id': 12, 'nombre': 'Taller Luis'},
                ],
              },
              'ficha_en': {'grupo': true, 'nombre': 'Cobranza'},
            });
          case 'detalle':
            return respuestaJson({
              'ok': true,
              'cobro': detalle ??
                  {
                    'id': 888,
                    'existe': true,
                    'clase': 'cobro',
                    'estado': 'registrado',
                    'estado_label': 'Registrado',
                    'cliente': {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                    'clientes': [
                      {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                      {'id': 12, 'nombre': 'Taller Luis'},
                    ],
                    'metodo': 'transferencia',
                    'metodo_label': 'Transferencia',
                    'banco': 'Banesco 0134',
                    'monto_bs': 14000,
                    'tasa': 40,
                    'tasa_tipo': 'bcv',
                    'total_usd': 350,
                    'iva_usd': 0,
                    'ref': '654321',
                    'fecha_pago': '2026-12-04',
                    'facturas': [
                      {'numero': '0001', 'monto': 200, 'pagada': true},
                      {'numero': '0002', 'monto': 150, 'pagada': true},
                    ],
                    'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
                    'vendedor': 'Ana Pérez',
                    'registrado_en': '2026-12-04 07:45:00',
                    'pasos': [],
                    'fotos': 1,
                    'del_chat': true,
                  },
            });
          case 'para_editar':
            return respuestaJson({
              'ok': true,
              'inicio': {
                'hoy': '2026-12-04',
                'minima': '2026-11-27',
                'billetes': [1, 5, 10, 20, 50, 100],
                'bancos': ['Banesco 0134'],
                'tasas': tasasJson(usdt: 45),
                'max_fotos': 5,
                'max_bytes': 5242880,
                'es_cobranza': false,
                'puede_multi_cliente': true,
                'negociacion': negociacionJson,
              },
              'datos_cliente': paraEditar ??
                  {
                    'deuda': 350,
                    'en_revision': 0,
                    'tasa_habitual': 'bcv',
                    'tasas': tasasJson(usdt: 45),
                    'facturas': [
                      {'numero': '0001', 'contact_id': 9, 'cliente_nombre': 'Inversiones El Tornillo', 'fecha': '01/12/2026', 'total': 200, 'saldo': 200, 'vence': '2026-12-10', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 200, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'moneda': 'bcv'},
                      {'numero': '0002', 'contact_id': 12, 'cliente_nombre': 'Taller Luis', 'fecha': '02/12/2026', 'total': 150, 'saldo': 150, 'vence': '2026-12-12', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 150, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'moneda': 'bcv'},
                    ],
                  },
              'cobro': {
                'id': 888,
                'fotos_existentes': 1,
                'cliente': {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                'clientes': [
                  {'id': 9, 'nombre': 'Inversiones El Tornillo'},
                  {'id': 12, 'nombre': 'Taller Luis'},
                ],
                'metodo': 'transferencia',
                'monto': 14000,
                'fecha': '2026-12-04',
                'tasa_tipo': 'bcv',
                'tasa': 40,
                'banco': 'Banesco 0134',
                'ref': '654321',
                'reparto': [
                  {'numero': '0001', 'monto': 200},
                  {'numero': '0002', 'monto': 150},
                ],
                'pago_con_descuento': false,
                'nota': '',
                'iva': 0,
              },
            });
          default:
            return respuestaJson({'ok': true});
        }
      });

  testWidgets('CobroPantalla soporta Varios clientes, oculta remanente y envía contacts_multiples', (tester) async {
    final pedidos = <http.Request>[];
    final local = AlmacenEnMemoria();
    final api = Api(cliente: servidorMulti(pedidos: pedidos))..token = 'tok';

    await tester.pumpWidget(MaterialApp(home: CobroPantalla(api: api, local: local, miId: 3)));
    await tester.pumpAndSettle();

    // Activa "Varios clientes".
    final toggle = find.byKey(const ValueKey('cobro_multi_toggle'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    // Selecciona 2 clientes y avanza.
    await tester.tap(find.text('Inversiones El Tornillo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Taller Luis'));
    await tester.pumpAndSettle();

    expect(find.text('2 clientes · \$350,00'), findsOneWidget);
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Verifica que la petición cliente envió contacts_multiples=[9,12].
    final reqCli = pedidos.lastWhere((p) => p.url.queryParameters['accion'] == 'cliente');
    expect(reqCli.url.queryParameters['contact_id'], '9');
    expect(jsonDecode(reqCli.url.queryParameters['contacts_multiples']!), [9, 12]);

    // Paso 2: facturas de ambos clientes con su pastilla de cliente.
    expect(find.text('0001'), findsOneWidget);
    expect(find.text('0002'), findsOneWidget);
    expect(find.text('Inversiones El Tornillo'), findsWidgets);
    expect(find.text('Taller Luis'), findsWidgets);

    await tester.tap(find.text('0001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0002'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Paso 3: en cobro multi-cliente no aparece «Usar remanente».
    expect(find.byKey(const ValueKey('cobro_usar_remanente')), findsNothing);

    await tester.tap(find.text('Transferencia o pago móvil'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '14000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();
    expect(find.text('Foto del comprobante'), findsOneWidget);
  });

  test('CobroEstado envía contacts_multiples al revisar/guardar y restaura edición multi-cliente', () async {
    final pedidos = <http.Request>[];
    final local = AlmacenEnMemoria();
    final api = Api(cliente: servidorMulti(pedidos: pedidos))..token = 'tok';
    final est = CobroEstado(api: api, local: local, miId: 3);

    await est.iniciar();
    est.alternarModoMultiCliente(true);
    final recientes = est.recientes;
    final err = await est.elegirClientesMultiples(recientes);
    expect(err, isNull);
    expect(est.esMultiCliente, isTrue);
    expect(est.etiquetaClientes, 'Inversiones El Tornillo (+1 más)');
    expect(est.remanenteDisponible, isNull);

    est.marcar('0001');
    est.marcar('0002');
    await est.elegirMetodo('transferencia', null);
    est.monto = '14000';
    est.banco = 'Banesco 0134';
    est.ref = '654321';

    await est.revisar();
    final reqRev = pedidos.lastWhere((p) => p.url.queryParameters['accion'] == 'revisar');
    expect(jsonDecode(reqRev.url.queryParameters['contacts_multiples']!), [9, 12]);

    final errEnv = await est.enviar();
    expect(errEnv, isNull);
    final reqPost = pedidos.lastWhere((p) => p.method == 'POST');
    expect(reqPost.body, contains('name="contacts_multiples"'));
    expect(reqPost.body, contains('[9,12]'));

    // Cargar para editar un cobro multi-cliente.
    final estEdit = CobroEstado(api: api, local: local, miId: 3);
    expect(await estEdit.cargarParaEditar(888), isTrue);
    expect(estEdit.esMultiCliente, isTrue);
    expect(estEdit.clientes.map((c) => c.id).toList(), [9, 12]);
    expect(jsonDecode(estEdit.campos()['contacts_multiples']!), [9, 12]);
  });

  testWidgets('Ficha del chat y DetalleCobroPantalla muestran etiqueta y lista de Varios clientes', (tester) async {
    final local = AlmacenEnMemoria();
    final api = Api(cliente: servidorMulti())..token = 'tok';
    final est = CobroEstado(api: api, local: local, miId: 3);

    final ficha = FichaAccion(
      clave: 'cobro',
      entidadTipo: 'cobro',
      entidadId: 888,
      snapshot: {
        'id': 888,
        'clase': 'cobro',
        'estado': 'registrado',
        'estado_label': 'Registrado',
        'cliente': {'id': 9, 'nombre': 'Inversiones El Tornillo'},
        'clientes': [
          {'id': 9, 'nombre': 'Inversiones El Tornillo'},
          {'id': 12, 'nombre': 'Taller Luis'},
        ],
        'total_usd': 350,
        'metodo': 'transferencia',
        'metodo_label': 'Transferencia',
        'fecha_pago': '2026-12-04',
        'facturas': [
          {'numero': '0001', 'monto': 200},
          {'numero': '0002', 'monto': 150},
        ],
        'fotos': 0,
      },
    );

    expect(comentariosDe(ficha)?.titulo, contains('Inversiones El Tornillo (+1 más)'));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: ficha,
              contexto: ContextoFicha(api: api, miId: 3, local: local),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Inversiones El Tornillo (+1 más)'), findsOneWidget);
    expect(find.text('Inversiones El Tornillo · Taller Luis'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: DetalleCobroPantalla(estado: est, id: 888)));
    await tester.pumpAndSettle();

    expect(find.text('Inversiones El Tornillo (+1 más)'), findsAtLeastNWidgets(1));
    expect(find.text('Inversiones El Tornillo'), findsAtLeastNWidgets(1));
    expect(find.text('Taller Luis'), findsAtLeastNWidgets(1));

    // Deja completar el debounce de estado de `_CobroState` (400 ms) antes de cerrar el árbol.
    await tester.pump(const Duration(milliseconds: 500));
  });
}
