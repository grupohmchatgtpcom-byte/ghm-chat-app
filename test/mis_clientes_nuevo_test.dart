import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/mis_clientes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  testWidgets(
      'Visitas → Clientes muestra FAB Nuevo cliente, preselecciona predeterminada_id, valida obligatorios y registra cliente en cartera',
      (tester) async {
    Map<String, dynamic>? payloadEnviado;
    var vecesClientes = 0;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/rutas/chat/inicio')) {
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-21',
            'yo': {'id': 41, 'nombre': 'Vendedor TECNO'},
            'puede_armar': true,
            'puede_evaluar': true,
            'dias_alerta': 15,
          });
        }
        if (p.endsWith('/rutas/chat/mi-ruta')) {
          return respuestaJson({
            'ok': true,
            'fecha': '2026-12-21',
            'hoy': '2026-12-21',
            'vendedor_id': 41,
            'puede_evaluar': true,
            'ruta': null,
          });
        }
        if (p.endsWith('/rutas/chat/mis-clientes')) {
          vecesClientes++;
          return respuestaJson({
            'ok': true,
            'clientes': payloadEnviado == null
                ? const []
                : [
                    {
                      'id': 501,
                      'nombre': payloadEnviado!['nombre'],
                      'mobile': payloadEnviado!['telefono'],
                      'direccion': payloadEnviado!['direccion'],
                      'deuda': 0,
                      'con_deuda': false,
                      'asignado': false,
                    },
                  ],
            'conteos': {'todos': payloadEnviado == null ? 0 : 1},
            'hay_mas': false,
          });
        }
        if (p.endsWith('/rutas/chat/cliente-nuevo/datos')) {
          return respuestaJson({
            'ok': true,
            'puede_crear': true,
            'ubicaciones': [
              {'id': 2, 'nombre': 'GHM OIL'},
              {'id': 17, 'nombre': 'TECNO GHM GTO'},
            ],
            'predeterminada_id': 17,
          });
        }
        if (p.endsWith('/rutas/chat/cliente-nuevo') && r.method == 'POST') {
          payloadEnviado = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'success': true,
            'msg': 'Cliente registrado.',
            'cliente': {
              'id': 501,
              'nombre': payloadEnviado!['nombre'],
              'telefono': payloadEnviado!['telefono'],
              'cedula': payloadEnviado!['cedula'],
              'direccion': payloadEnviado!['direccion'],
              'deposito_id': payloadEnviado!['location_id'],
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..token = 'tok-41';

    await tester.pumpWidget(
      MaterialApp(
        home: MisClientesPantalla(api: api, conv: 10, pestana: 1),
      ),
    );
    await tester.pumpAndSettle();

    // 1. El FAB «Nuevo cliente» aparece en la pestaña 👥 Clientes y desaparece mientras se arma ruta.
    expect(find.byKey(const ValueKey('mc_fab_nuevo_cliente')), findsOneWidget);
    expect(find.text('Nuevo cliente'), findsOneWidget);

    await tester.tap(find.text('📌 Armar ruta'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mc_fab_nuevo_cliente')), findsNothing);

    await tester.tap(find.text('✕ Dejar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mc_fab_nuevo_cliente')), findsOneWidget);

    // 2. Abrimos el modal: preselecciona `predeterminada_id` (17 = TECNO GHM GTO) y valida obligatorios.
    await tester.tap(find.byKey(const ValueKey('mc_fab_nuevo_cliente')));
    await tester.pumpAndSettle();

    expect(find.text('TECNO GHM GTO'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('mc_nuevo_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mc_nuevo_btn_guardar')));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el nombre o razón social del cliente.'), findsOneWidget);

    // 3. Llenamos los campos y guardamos: envía `location_id: 17` y refresca la cartera sin crashear al cerrar.
    await tester.enterText(find.byKey(const ValueKey('mc_nuevo_nombre')), 'Inversiones El Sol C.A.');
    await tester.enterText(find.byKey(const ValueKey('mc_nuevo_cedula')), 'J-412345678');
    await tester.enterText(find.byKey(const ValueKey('mc_nuevo_telefono')), '04141234567');
    await tester.enterText(find.byKey(const ValueKey('mc_nuevo_direccion')), 'Av. Bolívar, Maturín');
    await tester.pumpAndSettle();

    final antes = vecesClientes;
    await tester.ensureVisible(find.byKey(const ValueKey('mc_nuevo_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mc_nuevo_btn_guardar')));
    await tester.pumpAndSettle();

    expect(payloadEnviado?['location_id'], 17);
    expect(payloadEnviado?['nombre'], 'Inversiones El Sol C.A.');
    expect(payloadEnviado?['cedula'], 'J-412345678');
    expect(payloadEnviado?['telefono'], '04141234567');
    expect(payloadEnviado?['direccion'], 'Av. Bolívar, Maturín');
    expect(vecesClientes, greaterThan(antes));
    expect(find.text('Inversiones El Sol C.A.'), findsOneWidget);
  });
}
