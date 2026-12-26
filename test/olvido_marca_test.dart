import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/olvido_marca.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('olvido_marca está registrada en herramientasNativas, herramientasDeGrupo y TipoFicha', () {
    expect(herramientasNativas.contains('olvido_marca'), isTrue);
    expect(herramientasDeGrupo.any((h) => h.$1 == 'olvido_marca' && h.$2 == '🕒'), isTrue);

    final ficha = FichaAccion(
      clave: 'olvido_marca',
      entidadTipo: 'olvido_marca',
      entidadId: 7,
      snapshot: const {'id': 7, 'folio': 'RM-0007', 'colaborador_nombre': 'Ana Pérez'},
    );
    expect(tipoDeFicha(ficha), TipoFicha.olvidoMarca);
    expect(ficha.titulo, 'Reporte de marca');
    expect(ficha.lineaPrincipal, 'Ana Pérez');
  });

  testWidgets('OlvidoMarcaPantalla muestra estado bloqueado cuando motivo_bloqueo viene presente', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        expect(req.url.path, endsWith('/olvido-marca/datos'));
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'ok': true,
            'ventana_horas': 36,
            'motivo_bloqueo': 'Tu cuenta no está enlazada a una ficha de colaborador.',
            'colaborador': null,
            'dias': [],
            'tipos': {},
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..token = 'ghmc_test';

    await tester.pumpWidget(MaterialApp(home: OlvidoMarcaPantalla(api: api, conversacionId: 223)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('olvido_marca_bloqueado')), findsOneWidget);
    expect(find.textContaining('no está enlazada'), findsOneWidget);
  });

  testWidgets('OlvidoMarcaPantalla preselecciona sugerido y envía JSON completo a /olvido-marca/guardar', (tester) async {
    Map<String, dynamic>? enviado;

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/olvido-marca/datos')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'ventana_horas': 36,
              'motivo_bloqueo': null,
              'colaborador': {
                'id': 42,
                'nombre': 'Carlos Gómez',
                'cargo': 'Vendedor',
                'empresa': 'GHM',
                'cedula': '12345678',
              },
              'dias': [
                {
                  'fecha': '2026-12-23',
                  'etiqueta': 'Ayer · Mié 23 dic',
                  'horas_restantes': 18.5,
                  'sugerido': 'sin_salida',
                  'marcas': {
                    'entrada': {'clave': 'entrada', 'nombre': 'Entrada', 'hhmm': '08:04', 'hora': '8:04 a. m.'},
                    'salida': {'clave': 'salida', 'nombre': 'Salida', 'hhmm': null, 'hora': null},
                    'reingreso': {'clave': 'reingreso', 'nombre': 'Reingreso', 'hhmm': null, 'hora': null},
                    'salida_final': {'clave': 'salida_final', 'nombre': 'Salida final', 'hhmm': null, 'hora': null},
                  },
                  'reportes': [
                    {
                      'id': 3,
                      'tipo_reporte': 'sin_entrada',
                      'tipo_etiqueta': 'No marqué la entrada',
                      'estado': 'aprobado',
                      'estado_etiqueta': 'Marca registrada',
                    },
                  ],
                },
              ],
              'tipos': {
                'sin_salida': {'etiqueta': 'Olvidé marcar la salida', 'marca_tipo': 'salida', 'pide_hora': true},
                'sin_asistencia': {'etiqueta': 'No marqué asistencia ese día', 'marca_tipo': null, 'pide_hora': false},
                'corregir_hora': {'etiqueta': 'Corregir una marca', 'marca_tipo': null, 'pide_hora': true},
              },
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/olvido-marca/guardar')) {
          enviado = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode({'ok': true, 'id': 15, 'mensaje_id': 9901})),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..token = 'ghmc_test';

    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String? resultadoPop;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultadoPop = await abrirOlvidoMarca(ctx, api: api, conversacionId: 223);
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

    expect(find.text('Ayer · Mié 23 dic'), findsOneWidget);
    expect(find.text('⏱ 18.5h restantes'), findsOneWidget);
    expect(find.text('8:04 a. m.'), findsOneWidget);
    expect(find.text('Sin marcar'), findsNWidgets(3));

    // Usar chip rápido de motivo y enviar
    await tester.tap(find.text('Se me olvidó al salir'));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('olvido_marca_enviar')));
    await tester.pumpAndSettle();

    expect(enviado, isNotNull);
    expect(enviado!['conversacion_id'], 223);
    expect(enviado!['fecha'], '2026-12-23');
    expect(enviado!['tipo_reporte'], 'sin_salida');
    expect(enviado!['marca_tipo'], 'salida');
    expect(enviado!['hora_reportada'], '17:30');
    expect(enviado!['motivo'], 'Se me olvidó marcar al salir');
    expect(resultadoPop, 'Reporte de marca enviado al grupo.');
  });

  testWidgets('TarjetaOlvidoMarca hidrata en lote, muestra botones a RRHH (no propios) y actualiza al aprobar', (tester) async {
    Map<String, dynamic>? accionPayload;

    final snapInicial = <String, dynamic>{
      'id': 21,
      'folio': 'RM-0021',
      'colaborador_id': 42,
      'colaborador_nombre': 'Carlos Gómez',
      'colaborador_cargo': 'Vendedor',
      'fecha': '2026-12-23',
      'fecha_texto': 'Miércoles 23 de diciembre de 2026',
      'tipo_reporte': 'sin_salida',
      'tipo_etiqueta': 'Olvidé marcar la salida',
      'marca_tipo': 'salida',
      'marca_nombre': 'Salida',
      'hora_reportada': '17:40',
      'hora_reportada_txt': '5:40 p. m.',
      'motivo': 'Se me olvidó marcar al salir de tienda.',
      'estado': 'pendiente',
      'marcas': {
        'entrada': {'nombre': 'Entrada', 'hora': '8:02 a. m.'},
        'salida': {'nombre': 'Salida', 'hora': null},
        'reingreso': {'nombre': 'Reingreso', 'hora': null},
        'salida_final': {'nombre': 'Salida final', 'hora': null},
      },
      'creado_en': '24/12/2026 08:15 am',
    };

    final apiRrhh = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/olvido-marca/estado-lote')) {
          expect(req.url.queryParameters['ids'], '21');
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'items': {'21': snapInicial},
              'puede_gestionar': true,
              'permisos': {'registrar_manual': true, 'corregir': true, 'ausencias': true},
              'mi_colaborador_id': 99,
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/olvido-marca/21/accion')) {
          accionPayload = jsonDecode(req.body) as Map<String, dynamic>;
          final snapAprobado = <String, dynamic>{
            ...snapInicial,
            'estado': 'aprobado',
            'hora_aplicada': '17:40',
            'hora_aplicada_txt': '5:40 p. m.',
            'resuelto_por': 'María RRHH',
            'resuelto_en': '24/12/2026 08:20 am',
            'marcas': {
              ...snapInicial['marcas'] as Map<String, dynamic>,
              'salida': {'nombre': 'Salida', 'hora': '5:40 p. m.'},
            },
          };
          return http.Response.bytes(
            utf8.encode(jsonEncode({'ok': true, 'snapshot': snapAprobado})),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('', 404);
      }),
    )..token = 'ghmc_rrhh';

    final ficha = FichaAccion(
      clave: 'olvido_marca',
      entidadTipo: 'olvido_marca',
      entidadId: 21,
      snapshot: snapInicial,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: ficha,
              contexto: ContextoFicha(api: apiRrhh, mensajeId: 500),
            ),
          ),
        ),
      ),
    );

    // Esperar el timer de 120 ms del lote
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.text('REPORTE DE MARCA · PENDIENTE'), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_aprobar_21')), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_rechazar_21')), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_ver_asistencias_21')), findsOneWidget);
    // Ya tiene entrada, así que NO debe salir «Justificar día»
    expect(find.byKey(const ValueKey('ficha_olvido_marca_justificar_21')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ficha_olvido_marca_aprobar_21')));
    await tester.pumpAndSettle();

    expect(accionPayload, isNotNull);
    expect(accionPayload!['accion'], 'aprobar_marca');
    expect(accionPayload!['marca_tipo'], 'salida');
    expect(accionPayload!['hora'], '17:40');

    // La tarjeta se actualiza de inmediato a MARCA REGISTRADA y oculta botones pendientes
    expect(find.text('MARCA REGISTRADA'), findsOneWidget);
    expect(find.textContaining('Aprobado por María RRHH'), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_aprobar_21')), findsNothing);
    // RRHH sigue viendo el acceso rápido a Asistencias
    expect(find.byKey(const ValueKey('ficha_olvido_marca_ver_asistencias_21')), findsOneWidget);
  });

  testWidgets('TarjetaOlvidoMarca NO muestra botones de resolución cuando mi_colaborador_id == colaborador_id', (tester) async {
    final snap = <String, dynamic>{
      'id': 30,
      'folio': 'RM-0030',
      'colaborador_id': 42,
      'colaborador_nombre': 'Carlos Gómez',
      'fecha': '2026-12-23',
      'tipo_reporte': 'sin_asistencia',
      'tipo_etiqueta': 'No marqué asistencia ese día',
      'motivo': 'Estaba en ruta fuera de la ciudad.',
      'estado': 'pendiente',
      'marcas': {
        'entrada': {'nombre': 'Entrada', 'hora': null},
        'salida': {'nombre': 'Salida', 'hora': null},
        'reingreso': {'nombre': 'Reingreso', 'hora': null},
        'salida_final': {'nombre': 'Salida final', 'hora': null},
      },
    };

    final apiPropio = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/olvido-marca/estado-lote')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'items': {'30': snap},
              'puede_gestionar': true,
              'permisos': {'registrar_manual': true, 'ausencias': true},
              'mi_colaborador_id': 42, // ¡Es su propio reporte!
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('', 404);
      }),
    )..token = 'ghmc_propio';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: FichaAccion(clave: 'olvido_marca', entidadTipo: 'olvido_marca', entidadId: 30, snapshot: snap),
              contexto: ContextoFicha(api: apiPropio, mensajeId: 501),
            ),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ficha_olvido_marca_aprobar_30')), findsNothing);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_justificar_30')), findsNothing);
    expect(find.byKey(const ValueKey('ficha_olvido_marca_rechazar_30')), findsNothing);
  });
}
