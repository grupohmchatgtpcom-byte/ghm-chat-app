import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/solicitudes_deuda.dart';
import 'package:chat_ghm/pantallas/solicitudes_deuda_form.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('solicitud_deuda está registrada en herramientas, TipoFicha y MiPanel', () {
    expect(herramientasNativas.contains('solicitud_deuda'), isTrue);
    expect(herramientasDeGrupo.any((h) => h.$1 == 'solicitud_deuda'), isTrue);

    final ficha = FichaAccion(
      clave: 'solicitud_deuda',
      entidadTipo: 'solicitud_deuda',
      entidadId: 12,
      snapshot: const {'id': 12, 'folio': 'SD-0012', 'colaborador_nombre': 'Pedro Salazar'},
    );
    expect(tipoDeFicha(ficha), TipoFicha.solicitudDeuda);
    expect(ficha.titulo, 'Solicitud de carga de deuda');

    final panel = MiPanel.fromJson({
      'datos': {
        'secciones': {'solicitudes_deuda': true},
      },
      'solicitudes_deuda_resumen': {
        'pendientes': 3,
        'monto_pendiente_usd': 145.5,
        'subtitulo': '3 pendientes · \$145,50',
      },
    });
    expect(panel.ve('solicitudes_deuda'), isTrue);
    expect(panel.solicitudesDeudaResumen?['pendientes'], 3);
  });

  testWidgets('NuevaSolicitudDeudaPantalla destaca de_mi_tienda, calcula Bs en vivo y envía multipart', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    http.Request? postReq;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/solicitudes-deuda/datos')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'tasa_bcv': 100.0,
              'tipos_deuda': [
                {'id': 2, 'nombre': 'Inventario', 'codigo': 'inventario'},
              ],
              'colaboradores_elegibles': [
                {
                  'id': 10,
                  'nombre': 'Zuleima Otros',
                  'cedula': '111',
                  'cargo': 'Cajera',
                  'sede_nombre': 'Sede Norte',
                  'saldo_actual_usd': 0,
                  'de_mi_tienda': false,
                },
                {
                  'id': 11,
                  'nombre': 'Alberto Local',
                  'cedula': '222',
                  'cargo': 'Almacenista',
                  'sede_nombre': 'GHM OIL GTO',
                  'saldo_actual_usd': 25.0,
                  'de_mi_tienda': true,
                },
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/solicitudes-deuda/guardar')) {
          postReq = req;
          return http.Response.bytes(
            utf8.encode(jsonEncode({'ok': true, 'id': 44, 'folio': 'SD-0044', 'mensaje_id': 9001})),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..token = 'ghmc_test';

    String? msgPop;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  msgPop = await abrirNuevaSolicitudDeuda(ctx, api: api, conversacionId: 320);
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    // Abrir selector de colaborador: Alberto Local (de_mi_tienda == true) sale primero con pill Mi tienda
    await tester.tap(find.byKey(const ValueKey('sd_elegir_colaborador')));
    await tester.pumpAndSettle();
    expect(find.text('🏪 Mi tienda'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sd_colab_item_11')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('sd_monto_usd')), '50');
    await tester.enterText(find.byKey(const ValueKey('sd_cuotas')), '2');
    await tester.enterText(find.byKey(const ValueKey('sd_motivo')), 'Rotura de envase en almacén');
    await tester.pump();

    // Cálculo en vivo: Bs 5.000,00 y saldo $25,00 -> $75,00
    expect(find.text('Bs 5.000,00'), findsOneWidget);
    expect(find.textContaining('\$25,00 → \$75,00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sd_enviar')));
    await tester.pumpAndSettle();

    expect(postReq, isNotNull);
    expect(postReq!.headers['content-type'], contains('multipart/form-data'));
    final cuerpo = utf8.decode(postReq!.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('name="colaborador_id"\r\n\r\n11'));
    expect(cuerpo, contains('name="monto_usd"\r\n\r\n50.00'));
    expect(cuerpo, contains('name="cuotas_sugeridas"\r\n\r\n2'));
    expect(cuerpo, contains('Rotura de envase en almacén'));
    expect(msgPop, 'Solicitud SD-0044 enviada a Deudas de colaboradores.');
  });

  testWidgets('TarjetaSolicitudDeuda hidrata en lote y permite aprobar ajustando monto/cuotas', (tester) async {
    Map<String, dynamic>? accionBody;
    final snapPend = <String, dynamic>{
      'id': 55,
      'folio': 'SD-0055',
      'estado': 'pendiente',
      'estado_etiqueta': 'Pendiente',
      'colaborador_id': 11,
      'colaborador_nombre': 'Alberto Local',
      'colaborador_cargo': 'Almacenista',
      'sede_nombre': 'GHM OIL GTO',
      'tipo_deuda_id': 2,
      'tipo_deuda_nombre': 'Inventario',
      'monto_solicitado_usd': 40.0,
      'monto_solicitado_bs': 4000.0,
      'tasa_bcv': 100.0,
      'cuotas_sugeridas': 2,
      'cuota_estimada_usd': 20.0,
      'saldo_previo_usd': 10.0,
      'saldo_posterior_usd': 50.0,
      'motivo': 'Faltante en entrega de mercancía',
      'fotos': const <String>[],
      'solicitado_por': 'Tienda GTO',
      'creado_en': '26/12/2026 10:00 am',
    };

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/solicitudes-deuda/estado-lote')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'puede_aprobar': true,
              'items': {'55': snapPend},
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/solicitudes-deuda/datos')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'tipos_deuda': [
                {'id': 2, 'nombre': 'Inventario'},
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/solicitudes-deuda/55/accion')) {
          accionBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'snapshot': {
                ...snapPend,
                'estado': 'aprobada',
                'monto_aprobado_usd': 35.0,
                'monto_aprobado_bs': 3500.0,
                'saldo_posterior_usd': 45.0,
                'movimiento_id': 888,
                'resuelto_por': 'Dirección',
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('', 404);
      }),
    )..token = 'ghmc_admin';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: FichaAccion(
                clave: 'solicitud_deuda',
                entidadTipo: 'solicitud_deuda',
                entidadId: 55,
                snapshot: snapPend,
              ),
              contexto: ContextoFicha(api: api, mensajeId: 777),
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ficha_sd_aprobar_55')), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_sd_rechazar_55')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ficha_sd_aprobar_55')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('sd_aprobar_monto')), '35');
    await tester.tap(find.byKey(const ValueKey('sd_aprobar_confirmar')));
    await tester.pumpAndSettle();

    expect(accionBody, isNotNull);
    expect(accionBody!['accion'], 'aprobar');
    expect(accionBody!['monto_aprobado_usd'], 35.0);
    expect(find.text('CARGA APROBADA · EN DEUDA'), findsOneWidget);
    expect(find.textContaining('Mov. #888'), findsOneWidget);
  });

  testWidgets('SolicitudesDeudaPantalla muestra KPIs, filtros y listado en Mi panel', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'ok': true,
            'puede_aprobar': true,
            've_todas': true,
            'tasa_bcv': 100.0,
            'tipos_deuda': [],
            'colaboradores_elegibles': [],
            'sedes': ['GHM OIL GTO'],
            'kpis': {
              'pendientes': 1,
              'monto_pendiente_usd': 80.0,
              'aprobadas_mes': 4,
              'monto_aprobado_mes_usd': 310.0,
              'rechazadas': 0,
              'total_visibles': 5,
            },
            'solicitudes': [
              {
                'id': 91,
                'folio': 'SD-0091',
                'estado': 'pendiente',
                'estado_etiqueta': 'Pendiente',
                'colaborador_id': 11,
                'colaborador_nombre': 'Alberto Local',
                'sede_nombre': 'GHM OIL GTO',
                'monto_solicitado_usd': 80.0,
                'cuotas_sugeridas': 2,
                'motivo': 'Daño de mercancía',
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..token = 'ghmc_admin';

    await tester.pumpWidget(MaterialApp(home: SolicitudesDeudaPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('SD-0091'), findsOneWidget);
    expect(find.text('Alberto Local'), findsOneWidget);
    expect(find.byKey(const ValueKey('sd_dash_aprobar_91')), findsOneWidget);
  });
}
