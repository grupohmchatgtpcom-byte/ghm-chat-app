import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/deudas_colaboradores.dart';
import 'package:chat_ghm/pantallas/deudas_colaboradores_form.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

Map<String, dynamic> _datosMock() => {
      'ok': true,
      'tasa_bcv': 50.0,
      'puede_crear': true,
      'tipos_deuda': [
        {'id': 1, 'nombre': 'Préstamo', 'codigo': 'prestamo'},
        {'id': 2, 'nombre': 'Adelanto', 'codigo': 'adelanto'},
      ],
      'kpis': {
        'con_deuda': 1,
        'saldados': 1,
        'total_colaboradores': 2,
        'saldo_pendiente_usd': 150.0,
        'saldo_pendiente_bs': 7500.0,
        'creditos_mes_usd': 200.0,
        'debitos_mes_usd': 50.0,
      },
      'colaboradores': [
        {
          'id': 12,
          'nombre': 'Carlos Mendoza',
          'cedula': 'V-19000111',
          'cargo': 'Chofer',
          'foto': 'https://sistema.grupohmvenezuela.com/colaboradores/12/avatar',
          'saldo_usd': 150.0,
          'saldo_bs': 7500.0,
          'con_deuda': true,
          'tipos_activos': ['Préstamo'],
        },
        {
          'id': 15,
          'nombre': 'Ana Ríos',
          'cedula': 'V-24000222',
          'cargo': 'Cajera',
          'foto': 'https://sistema.grupohmvenezuela.com/colaboradores/15/avatar',
          'saldo_usd': 0.0,
          'saldo_bs': 0.0,
          'con_deuda': false,
          'tipos_activos': [],
        },
      ],
      'recientes': [
        {
          'id': 709,
          'colaborador_id': 12,
          'colaborador_nombre': 'Carlos Mendoza',
          'tipo': 'credito',
          'tipo_deuda_nombre': 'Préstamo',
          'monto_usd': 150.0,
          'monto_bs': 7500.0,
          'concepto': 'Préstamo cauchos',
          'fecha_corta': '15/12/2026',
        },
      ],
    };

Map<String, dynamic> _detalleMock(int id, double saldo) => {
      'ok': true,
      'tasa_bcv': 50.0,
      'colaborador': {
        'id': id,
        'nombre': id == 12 ? 'Carlos Mendoza' : 'Ana Ríos',
        'cedula': id == 12 ? 'V-19000111' : 'V-24000222',
        'cargo': id == 12 ? 'Chofer' : 'Cajera',
        'foto': 'https://sistema.grupohmvenezuela.com/colaboradores/$id/avatar',
        'saldo_usd': saldo,
        'saldo_bs': saldo * 50.0,
        'cuota_sugerida': saldo > 0 ? 50.0 : 0.0,
        'tipos_activos': saldo > 0 ? ['Préstamo'] : [],
      },
      'movimientos': saldo > 0
          ? [
              {
                'id': 709,
                'tipo': 'credito',
                'tipo_deuda_nombre': 'Préstamo',
                'monto_usd': 150.0,
                'monto_bs': 7500.0,
                'saldo_despues': 150.0,
                'concepto': 'Préstamo cauchos',
                'referencia': 'REC-10',
                'observacion': '3 cuotas',
                'origen_label': 'Manual',
                'fecha_corta': '15/12/2026',
              },
            ]
          : [],
    };

void main() {
  test('tipoDeFicha, herramientasNativas y urlFotoRrhh soportan deuda_colaborador y avatares absolutos', () {
    final f = FichaAccion.fromJson(const {
      'entidad_tipo': 'deuda_colaborador',
      'entidad_id': 709,
      'clave': 'deuda_colaborador',
      'snapshot': {},
    });
    expect(tipoDeFicha(f), TipoFicha.deudaColaborador);
    expect(herramientasNativas.contains('deuda_colaborador'), isTrue);
    expect(
      urlFotoRrhh('https://sistema.grupohmvenezuela.com/colaboradores/12/avatar'),
      '$apiBase/colaboradores/12/avatar',
    );
  });

  testWidgets('TarjetaDeudaColaborador renderiza Crédito, Débito saldado y abre Estado de cuenta', (tester) async {
    int? detalleConsultado;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/datos')) {
          return respuestaJson(_datosMock());
        }
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/colaborador/12')) {
          detalleConsultado = 12;
          return respuestaJson(_detalleMock(12, 150.0));
        }
        if (req.url.path.contains('/avatar')) {
          return http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'});
        }
        return respuestaJson({'ok': true});
      }),
    );

    final fichaCred = FichaAccion.fromJson(const {
      'entidad_tipo': 'deuda_colaborador',
      'entidad_id': 709,
      'clave': 'deuda_colaborador',
      'snapshot': {
        'operacion': 'credito',
        'folio': 'CXP-709',
        'movimiento_id': 709,
        'colaborador_id': 12,
        'colaborador_nombre': 'Carlos Mendoza',
        'colaborador_cedula': 'V-19000111',
        'colaborador_cargo': 'Chofer',
        'colaborador_foto': 'https://sistema.grupohmvenezuela.com/colaboradores/12/avatar',
        'tipo_deuda_nombre': 'Préstamo',
        'monto_usd': 150.0,
        'monto_bs': 7500.0,
        'tasa': 50.0,
        'cuotas_sugeridas': 3,
        'saldo_anterior': 0.0,
        'saldo_actual': 150.0,
        'saldado': false,
        'concepto': 'Préstamo cauchos',
        'referencia': 'REC-10',
        'observacion': 'Descontar quincenal',
        'fecha_corta': '15/12/2026',
        'registrado_por': 'Admin GHM',
      },
    });

    final fichaDeb = FichaAccion.fromJson({
      'entidad_tipo': 'deuda_colaborador',
      'entidad_id': 710,
      'clave': 'deuda_colaborador',
      'snapshot': {
        ...fichaCred.snapshot,
        'operacion': 'debito',
        'folio': 'CXP-710',
        'movimiento_id': 710,
        'tipo_deuda_nombre': 'Abono',
        'saldo_anterior': 150.0,
        'saldo_actual': 0.0,
        'saldado': true,
        'concepto': 'Cancelación total',
      },
    });

    // Verificar en ancho angosto (320px) sin desbordamiento.
    tester.view.physicalSize = const Size(320, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              TarjetaFicha(ficha: fichaCred, contexto: ContextoFicha(api: api, mensajeId: 501)),
              const SizedBox(height: 12),
              TarjetaFicha(ficha: fichaDeb, contexto: ContextoFicha(api: api, mensajeId: 502)),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('CRÉDITO · SUMÓ DEUDA'), findsOneWidget);
    expect(find.text('CXP-709'), findsOneWidget);
    expect(find.text('+\$150,00'), findsOneWidget);
    expect(find.text('DÉBITO · PAGO / ABONO'), findsOneWidget);
    expect(find.text('CXP-710'), findsOneWidget);
    expect(find.text('-\$150,00'), findsOneWidget);
    expect(find.text('✓ Saldado (\$0,00)'), findsOneWidget);

    // Tocar «Ver estado de cuenta» abre DeudasColaboradoresPantalla directo en colaborador 12.
    await tester.tap(find.byKey(const ValueKey('dcol_btn_estado_cuenta')).first);
    await tester.pumpAndSettle();

    expect(detalleConsultado, 12);
    expect(find.byKey(const ValueKey('dc_hoja_estado_cuenta')), findsOneWidget);
    expect(find.text('Cuota sugerida'), findsOneWidget);
  });

  testWidgets('DeudasColaboradoresPantalla filtra colaboradores, muestra Recientes y deshabilita pago en saldo 0', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/datos')) {
          return respuestaJson(_datosMock());
        }
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/colaborador/15')) {
          return respuestaJson(_detalleMock(15, 0.0));
        }
        if (req.url.path.contains('/avatar')) {
          return http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'});
        }
        return respuestaJson({'ok': true});
      }),
    );

    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: DeudasColaboradoresPantalla(api: api)));
    await tester.pumpAndSettle();

    // Por defecto muestra «Con deuda»: Carlos sí, Ana no.
    expect(find.text('\$150,00'), findsWidgets);
    expect(find.text('Carlos Mendoza'), findsOneWidget);
    expect(find.text('Ana Ríos'), findsNothing);

    // Al tocar «Al día» aparece Ana Ríos y al abrir su estado de cuenta el botón de pago está deshabilitado.
    await tester.tap(find.byKey(const ValueKey('dc_filtro_al_dia')));
    await tester.pumpAndSettle();
    expect(find.text('Ana Ríos'), findsOneWidget);

    await tester.tap(find.text('Ana Ríos'));
    await tester.pumpAndSettle();
    final btnPago = tester.widget<FilledButton>(find.byKey(const ValueKey('dc_det_btn_debito')));
    expect(btnPago.onPressed, isNull);

    // Cerrar hoja y cambiar a pestaña Recientes.
    Navigator.of(tester.element(find.byKey(const ValueKey('dc_hoja_estado_cuenta')))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dc_tab_recientes')));
    await tester.pumpAndSettle();
    expect(find.text('Préstamo cauchos'), findsOneWidget);
  });

  testWidgets('NuevoMovimientoDeudaPantalla crea tipo inline, valida exceso en Débito y usa Saldar', (tester) async {
    String? tipoCreado;
    Map<String, dynamic>? payloadEnviado;

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/datos')) {
          return respuestaJson(_datosMock());
        }
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/tipos')) {
          tipoCreado = req.bodyFields['nombre'];
          return respuestaJson({
            'ok': true,
            'tipo': {'id': 9, 'nombre': tipoCreado, 'codigo': 'uniforme'},
          });
        }
        if (req.url.path.endsWith('/mi-panel/deudas-colaboradores/movimiento')) {
          payloadEnviado = Map<String, dynamic>.from(req.bodyFields);
          return respuestaJson({
            'ok': true,
            'mensaje': 'Pago/abono registrado y ficha enviada a CxP de colaboradores.',
            'saldo_anterior': 150.0,
            'saldo_nuevo': 0.0,
            'saldado': true,
          });
        }
        if (req.url.path.contains('/avatar')) {
          return http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'});
        }
        return respuestaJson({'ok': true});
      }),
    );

    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: NuevoMovimientoDeudaPantalla(api: api, colaboradorInicial: 12),
    ));
    await tester.pumpAndSettle();

    // 1. Crear tipo inline en modo Crédito.
    await tester.tap(find.byKey(const ValueKey('dc_btn_agregar_tipo')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('dc_input_nuevo_tipo')), 'Uniforme');
    await tester.tap(find.byKey(const ValueKey('dc_btn_guardar_tipo')));
    await tester.pumpAndSettle();
    expect(tipoCreado, 'Uniforme');
    expect(find.text('Uniforme'), findsOneWidget);

    // 2. Cambiar a Débito y probar monto mayor al saldo ($200 > $150) -> alerta roja y botón deshabilitado.
    await tester.tap(find.byKey(const ValueKey('dc_op_debito')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('dc_input_monto')), '200');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dc_alerta_excede')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('dc_btn_guardar'))).onPressed, isNull);

    // 3. Tocar «Saldar $150,00», escribir concepto y registrar.
    await tester.tap(find.byKey(const ValueKey('dc_btn_saldar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dc_alerta_excede')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('dc_input_concepto')), 'Pago total');
    await tester.ensureVisible(find.byKey(const ValueKey('dc_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dc_btn_guardar')));
    await tester.pumpAndSettle();

    expect(payloadEnviado?['tipo'], 'debito');
    expect(payloadEnviado?['colaborador_id'], '12');
    expect(payloadEnviado?['monto_usd'], '150.00');
    expect(payloadEnviado?['concepto'], 'Pago total');
  });

  testWidgets('BotonDeudasColaboradoresPanel muestra badge y subtítulo', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            BotonDeudasColaboradoresPanel(
              api: api,
              vez: 1,
              resumenInicial: const {'con_deuda': 4, 'saldo_pendiente_txt': '\$620,50'},
              alTocar: () {},
            ),
            BotonDeudasColaboradoresPanel(
              api: api,
              vez: 2,
              resumenInicial: const {'con_deuda': 0, 'saldo_pendiente_txt': '\$0,00'},
              alTocar: () {},
            ),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Deudas de colaboradores'), findsNWidgets(2));
    expect(find.text('4'), findsOneWidget);
    expect(find.text('\$620,50 pendiente'), findsOneWidget);
    expect(find.text('Todo saldado'), findsOneWidget);
  });
}
