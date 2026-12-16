import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/entregas_ghm.dart';
import 'package:chat_ghm/pantallas/entregas_ghm_hacer.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _snapshotEntrega({
  int id = 18,
  String estado = 'entregada',
  bool? puedeConfirmar,
  String? recibidaNota,
}) =>
    {
      'tipo_tarjeta': 'entrega_ghm',
      'id': id,
      'entrega_id': id,
      'folio': 'ENT-0018',
      'estado': estado,
      'estado_label': estado == 'recibida' ? 'Recibida' : 'Entregada',
      'de_user_id': 7,
      'de_colaborador_id': 11,
      'de_nombre': 'Jesús Ruiz',
      'de_cargo': 'Sistemas',
      'de_foto': '',
      'de_iniciales': 'JR',
      'para_user_id': 25,
      'para_colaborador_id': 44,
      'para_nombre': 'María Figueroa',
      'para_cargo': 'Administración',
      'para_empresa': 'GRUPO HM',
      'para_foto': '',
      'para_iniciales': 'MF',
      'nota': 'Entrega de llaves y carpeta de soportes',
      'fotos': [
        {
          'idx': 0,
          'ruta': 'uploads/entregas_ghm/2026/12/ent_18_0.jpg',
          'nombre': 'foto_1.jpg',
          'mime': 'image/jpeg',
          'url': '/uploads/entregas_ghm/2026/12/ent_18_0.jpg',
        },
        {
          'idx': 1,
          'ruta': 'uploads/entregas_ghm/2026/12/ent_18_1.jpg',
          'nombre': 'foto_2.jpg',
          'mime': 'image/jpeg',
          'url': '/uploads/entregas_ghm/2026/12/ent_18_1.jpg',
        },
      ],
      'recibida_por_id': estado == 'recibida' ? 25 : null,
      'recibida_por_nombre': estado == 'recibida' ? 'María Figueroa' : null,
      'recibida_en': estado == 'recibida' ? '16/12/2026 05:15 PM' : null,
      'recibida_nota': recibidaNota,
      'fecha_corta': '16/12/2026 05:00 PM',
      if (puedeConfirmar != null) 'puede_confirmar': puedeConfirmar,
    };

void main() {
  group('1. Registro de herramienta hacer_entrega y TipoFicha.entregaGhm', () {
    test('está registrada en herramientasNativas, herramientasDeGrupo y tipoDeFicha', () {
      expect(herramientasNativas.contains('hacer_entrega'), isTrue);
      expect(herramientasDeGrupo.any((h) => h.$1 == 'hacer_entrega'), isTrue);

      final porEntidad = FichaAccion(
        clave: 'hacer_entrega',
        entidadTipo: 'entrega_ghm',
        entidadId: 18,
        snapshot: _snapshotEntrega(),
      );
      expect(tipoDeFicha(porEntidad), TipoFicha.entregaGhm);

      final porClave = FichaAccion(
        clave: 'hacer_entrega',
        entidadTipo: '',
        entidadId: 18,
        snapshot: const {},
      );
      expect(tipoDeFicha(porClave), TipoFicha.entregaGhm);
    });
  });

  group('2. MiPanel y mosaico BotonEntregasGhmPanel', () {
    test('MiPanel parsea secciones.entregas_ghm y entregas_ghm_resumen', () {
      final panel = MiPanel.fromJson({
        'ok': true,
        'datos': {
          'secciones': {'entregas_ghm': true},
          'pedidos': <dynamic>[],
          'solicitudes': <dynamic>[],
          'presupuestos': <dynamic>[],
          'descuentos': <dynamic>[],
        },
        'entregas_ghm_resumen': {
          'ok': true,
          've_todos': false,
          'total': 9,
          'hoy': 2,
          'por_recibir_mias': 3,
          'recibidas': 6,
        },
      });

      expect(panel.ve('entregas_ghm'), isTrue);
      expect(panel.entregasGhmResumen?['por_recibir_mias'], 3);
      expect(panel.entregasGhmResumen?['total'], 9);
    });

    testWidgets('BotonEntregasGhmPanel muestra conteo pendiente por confirmar recepción', (tester) async {
      final api = Api(cliente: MockClient((_) async => http.Response(jsonEncode({'ok': true}), 200)))..token = 'tok';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BotonEntregasGhmPanel(
              api: api,
              vez: 1,
              resumenInicial: const {
                'ok': true,
                'total': 5,
                'hoy': 1,
                'por_recibir_mias': 2,
                'recibidas': 3,
              },
              alTocar: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('mi_panel_entregas_ghm')), findsOneWidget);
      expect(find.text('Entregas GHM'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('2 por confirmar recepción'), findsOneWidget);
    });
  });

  group('3. TarjetaEntregaGhm en el chat y confirmación en vivo', () {
    testWidgets('sincroniza estado-tarjetas y confirma recepción actualizando la tarjeta', (tester) async {
      var estadoActual = 'entregada';
      String? notaConfirmada;

      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/entregas-ghm/estado-tarjetas')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'items': {
                  '18': _snapshotEntrega(
                    id: 18,
                    estado: estadoActual,
                    puedeConfirmar: estadoActual != 'recibida',
                    recibidaNota: notaConfirmada,
                  ),
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path.endsWith('/entregas-ghm/18/confirmar')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            notaConfirmada = (body['nota'] as String?) ?? '';
            estadoActual = 'recibida';
            return http.Response(
              jsonEncode({
                'ok': true,
                'msg': 'Recepción confirmada.',
                'item': _snapshotEntrega(
                  id: 18,
                  estado: 'recibida',
                  puedeConfirmar: false,
                  recibidaNota: notaConfirmada,
                ),
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      )..token = 'tok-dest';

      final ficha = FichaAccion(
        clave: 'hacer_entrega',
        entidadTipo: 'entrega_ghm',
        entidadId: 18,
        snapshot: _snapshotEntrega(id: 18, estado: 'entregada'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TarjetaFicha(
                ficha: ficha,
                contexto: ContextoFicha(api: api, mensajeId: 501, conv: 320, miId: 25),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.text('ENTREGA REGISTRADA · GHM'), findsOneWidget);
      expect(find.text('ENT-0018'), findsOneWidget);
      expect(find.text('Jesús Ruiz'), findsOneWidget);
      expect(find.text('María Figueroa'), findsOneWidget);
      expect(find.textContaining('Entrega de llaves y carpeta de soportes'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_entrega_ghm_confirmar_18')), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_entrega_ghm_detalle_18')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('ficha_entrega_ghm_confirmar_18')));
      await tester.tap(find.byKey(const ValueKey('ficha_entrega_ghm_confirmar_18')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('entrega_ghm_confirmar_nota')), 'Recibido completo en caja');
      await tester.tap(find.byKey(const ValueKey('entrega_ghm_confirmar_enviar')));
      await tester.pumpAndSettle();

      expect(notaConfirmada, 'Recibido completo en caja');
      expect(find.text('ENTREGA RECIBIDA · GHM'), findsOneWidget);
      expect(find.textContaining('Recibido por María Figueroa'), findsOneWidget);
      expect(find.textContaining('Recibido completo en caja'), findsOneWidget);
    });
  });

  group('4. Dashboard EntregasGhmPantalla y herramienta HacerEntregaPantalla', () {
    testWidgets('EntregasGhmPantalla muestra KPIs, listado y abre detalle inicial', (tester) async {
      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/entregas-ghm/lista')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                've_todos': false,
                'kpis': {'total': 4, 'hoy': 1, 'recibidas': 3, 'pendientes': 1},
                'items': [
                  _snapshotEntrega(id: 18, estado: 'entregada', puedeConfirmar: true),
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      )..token = 'tok-user';

      await tester.pumpWidget(
        MaterialApp(
          home: EntregasGhmPantalla(api: api, verInicialId: 18),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ENT-0018'), findsWidgets);
      expect(find.byKey(const ValueKey('entrega_ghm_detalle_confirmar')), findsOneWidget);
    });

    testWidgets('HacerEntregaPantalla busca destinatario sin tildes y exige al menos 1 foto', (tester) async {
      final api = Api(
        cliente: MockClient((req) async {
          if (req.url.path.endsWith('/entregas-ghm/personas')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'remitente': {
                  'user_id': 7,
                  'nombre': 'Jesús Ruiz',
                  'cargo': 'Sistemas',
                  'empresa': 'GRUPO HM',
                  'foto': '',
                  'iniciales': 'JR',
                },
                'personas': [
                  {
                    'key': 'c:44',
                    'tipo': 'colaborador',
                    'colaborador_id': 44,
                    'user_id': 25,
                    'nombre': 'María Figueroa',
                    'cargo': 'Administración',
                    'empresa': 'GRUPO HM',
                    'foto': '',
                    'iniciales': 'MF',
                  },
                  {
                    'key': 'c:50',
                    'tipo': 'colaborador',
                    'colaborador_id': 50,
                    'user_id': 31,
                    'nombre': 'Pedro Pérez',
                    'cargo': 'Almacén',
                    'empresa': 'GHM OIL',
                    'foto': '',
                    'iniciales': 'PP',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      )..token = 'tok-remitente';

      await tester.pumpWidget(MaterialApp(home: HacerEntregaPantalla(api: api, conv: 320)));
      await tester.pumpAndSettle();

      // Búsqueda sin acentos filtra a María Figueroa
      await tester.enterText(find.byKey(const ValueKey('hacer_entrega_buscar_para')), 'maria');
      await tester.pump();

      expect(find.byKey(const ValueKey('hacer_entrega_persona_c:44')), findsOneWidget);
      expect(find.byKey(const ValueKey('hacer_entrega_persona_c:50')), findsNothing);

      // Seleccionar destinatario y pulsar enviar sin foto valida que falta soporte fotográfico
      await tester.tap(find.byKey(const ValueKey('hacer_entrega_persona_c:44')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('hacer_entrega_enviar')));
      await tester.pump();

      expect(find.textContaining('foto'), findsWidgets);
    });
  });
}
