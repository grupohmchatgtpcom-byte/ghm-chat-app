import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cobro.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'fase6_cobro_test.dart' show facturasDeAntes, negociacionJson, tasasJson;

Map<String, dynamic> _devolucion({
  bool activa = true,
  bool puedeEditar = true,
  String por = 'María',
  String obs = 'Referencia incompleta',
}) =>
    {
      'activa': activa,
      'por': por,
      'por_id': 8,
      'fecha': '2026-11-24 09:15:00',
      'obs': obs,
      'corregido_at': null,
      'veces': 1,
      'puede_editar': puedeEditar,
    };

Map<String, dynamic> _cobroSnapshot(
  int id, {
  Map<String, dynamic>? devolucion,
  String ref = '123456',
  String estado = 'registrado',
  String estadoLabel = 'Registrado',
}) =>
    {
      'id': id,
      'existe': true,
      'clase': 'cobro',
      'estado': estado,
      'estado_label': estadoLabel,
      'cliente': {'id': 9, 'nombre': 'El Tornillo'},
      'metodo': 'transferencia',
      'metodo_label': 'Transferencia',
      'banco': 'Banesco 0134',
      'monto_bs': 4000,
      'tasa': 40,
      'tasa_tipo': 'bcv',
      'total_usd': 100,
      'iva_usd': 0,
      'ref': ref,
      'fecha_pago': '2026-10-22',
      'facturas': [
        {'numero': '0002', 'monto': 100},
      ],
      'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
      'vendedor': 'Ana Pérez',
      'registrado_en': '2026-10-22 09:10:00',
      'verificado': null,
      'procesado': null,
      'fotos': 2,
      'anticipo_exceso': false,
      'pago_con_descuento': false,
      'del_chat': true,
      'eliminacion': null,
      'recibido': null,
      'devolucion': devolucion,
    };

MockClient _servidorDevolverEditar({
  List<http.Request>? pedidos,
  Map<String, dynamic>? enEstado,
  List<Map<String, dynamic>>? mios,
  Map<String, dynamic>? detalle,
}) =>
    MockClient((r) async {
      pedidos?.add(r);
      final accion = r.url.queryParameters['accion'] ?? (r.method == 'POST' ? 'editar' : '');
      switch (accion) {
        case 'para_editar':
          return respuestaJson({
            'ok': true,
            'inicio': {
              'ok': true,
              'hoy': '2026-10-22',
              'minima': '2026-10-15',
              'billetes': [1, 5, 10, 20, 50, 100],
              'bancos': ['Banesco 0134'],
              'ultimo_banco': 'Banesco 0134',
              'tasas': tasasJson(usdt: 50),
              'max_fotos': 5,
              'max_bytes': 5242880,
              'negociacion': negociacionJson,
            },
            'datos_cliente': {
              'deuda': 300,
              'en_revision': 0,
              'facturas': facturasDeAntes(),
              'remanente': null,
              'tasa_habitual': 'bcv',
              'tasas': tasasJson(usdt: 50),
            },
            'cobro': {
              'id': 77,
              'cliente': {'id': 9, 'nombre': 'El Tornillo', 'deuda': 300},
              'metodo': 'transferencia',
              'divisa': null,
              'monto': 4000,
              'fecha': '2026-10-22',
              'tasa': 40,
              'tasa_tipo': 'bcv',
              'banco': 'Banesco 0134',
              'ref': '123456',
              'billetes': <String, int>{},
              'iva': 0,
              'reparto': [
                {'numero': '0002', 'monto': 100},
              ],
              'sobrante': null,
              'pago_con_descuento': false,
              'nota': 'Corrección inicial',
              'fotos_existentes': 2,
              'devolucion': _devolucion(),
            },
          });
        case 'revisar':
          return respuestaJson({
            'ok': true,
            'total_usd': 100,
            'sobrante': 0,
            'vendedor': 'Ana Pérez',
            'bloqueos': [],
            'avisos': [],
          });
        case 'editar':
          final actualizado = _cobroSnapshot(
            77,
            devolucion: null,
            ref: '998877',
          );
          return respuestaJson({
            'ok': true,
            'id': 77,
            'editado': true,
            'msg': 'Cobro #77 corregido y devuelto a Registrado.',
            'ficha': actualizado,
            'cobro': actualizado,
          });
        case 'estado':
          final snap = enEstado ?? _cobroSnapshot(77, devolucion: _devolucion());
          return respuestaJson({
            'ok': true,
            'cobros': {'${snap['id']}': snap},
            'puede_cxc2': false,
          });
        case 'mis_cobros':
          return respuestaJson({
            'ok': true,
            'mios': mios ??
                [
                  {
                    'id': 77,
                    'cliente': 'El Tornillo',
                    'fecha': '2026-10-22',
                    'total_usd': 100,
                    'metodo': 'transferencia',
                    'estado': 'registrado',
                    'factura': '0002',
                    'nota': '',
                    'registro': 'Ana Pérez',
                    'devuelto': true,
                    'devuelto_obs': 'Referencia incompleta',
                  },
                ],
            'de_mis_clientes': [],
          });
        case 'detalle':
          return respuestaJson({
            'ok': true,
            'cobro': detalle ??
                {
                  ..._cobroSnapshot(77, devolucion: _devolucion()),
                  'pasos': [
                    {'label': 'Registrado', 'hecho': true, 'actual': true, 'fecha': '2026-10-22 09:10:00', 'quien': 'Ana Pérez', 'nota': ''},
                    {'label': 'Verificado', 'hecho': false, 'actual': false, 'fecha': null, 'quien': null, 'nota': ''},
                    {'label': 'Procesado', 'hecho': false, 'actual': false, 'fecha': null, 'quien': null, 'nota': ''},
                  ],
                  'que_falta': 'Corregir cobro devuelto por CxC.',
                  'aprobado': null,
                  'hilo': {'comentarios': 0, 'sin_leer': 0, 'autores': []},
                },
          });
        default:
          return respuestaJson({'ok': false, 'error': 'Acción no esperada: $accion'}, 400);
      }
    });

void main() {
  test('cargarParaEditar precarga el cobro, envía editar_id y guarda accion=editar sin fotos nuevas', () async {
    final pedidos = <http.Request>[];
    final e = CobroEstado(
      api: Api(cliente: _servidorDevolverEditar(pedidos: pedidos)),
      local: AlmacenEnMemoria(),
      miId: 3,
      conv: 44,
    );

    expect(await e.cargarParaEditar(77), isTrue);
    expect(pedidos.first.url.queryParameters, {'accion': 'para_editar', 'id': '77'});
    expect(e.editarId, 77);
    expect(e.fotosExistentes, 2);
    expect(e.devolucionInfo?['por'], 'María');
    expect(e.devolucionInfo?['obs'], 'Referencia incompleta');
    expect(e.cliente?.id, 9);
    expect(e.facturas, hasLength(2));
    expect(e.metodo, 'transferencia');
    expect(e.monto, '4000,00');
    expect(e.fecha, '2026-10-22');
    expect(e.banco, 'Banesco 0134');
    expect(e.ref, '123456');
    expect(e.elegidas, ['0002']);
    expect(e.manual, {'0002': 100.0});
    expect(e.nota, 'Corrección inicial');
    expect(e.fotos, isEmpty);

    expect(e.campos()['editar_id'], '77');
    await e.revisar();
    expect(pedidos.last.url.queryParameters['accion'], 'revisar');
    expect(pedidos.last.url.queryParameters['editar_id'], '77');

    e.ref = '998877';
    expect(await e.enviar(), isNull);
    final envio = pedidos.last;
    final cuerpo = latin1.decode(envio.bodyBytes);
    expect(envio.method, 'POST');
    expect(cuerpo, contains('name="accion"\r\n\r\neditar'));
    expect(cuerpo, contains('name="editar_id"\r\n\r\n77'));
    expect(cuerpo, contains('name="n_fotos"\r\n\r\n0'));
    expect(e.enviado?['editado'], isTrue);
    e.dispose();
  });

  testWidgets('CobroPantalla(editarId): banner devuelto, conserva comprobantes, guarda corrección y devuelve snapshot', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: _servidorDevolverEditar(pedidos: pedidos));
    final local = AlmacenEnMemoria();
    Map<String, dynamic>? devueltoAlCerrar;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: FilledButton(
            onPressed: () async {
              devueltoAlCerrar = await abrirCobro(context, api: api, local: local, miId: 3, editarId: 77);
            },
            child: const Text('Abrir edición'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Abrir edición'));
    await tester.pumpAndSettle();

    // Paso 2 (facturas precargadas) + banner de devolución arriba
    expect(find.text('Devuelto por María: «Referencia incompleta»'), findsOneWidget);
    expect(find.text('Editando cobro #77 · El Tornillo'), findsOneWidget);
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Paso 3 (método y monto precargados)
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Paso 4 (comprobantes previos conservados sin exigir fotos nuevas)
    expect(find.text('Ya tiene 2 comprobantes'), findsOneWidget);
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Paso 5 (cuenta y referencia precargadas)
    await tester.tap(find.text('Siguiente'));
    await tester.pumpAndSettle();

    // Paso 6 (reparto)
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    // Paso 7 (revisión y guardado de corrección)
    expect(find.text('Revisar corrección'), findsOneWidget);
    expect(find.text('2 comprobantes actuales'), findsOneWidget);
    expect(find.text('Guardar corrección'), findsOneWidget);

    await tester.tap(find.text('Guardar corrección'));
    await tester.pumpAndSettle();

    expect(find.text('Cobro #77 corregido'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();

    expect(devueltoAlCerrar, isNotNull);
    expect(devueltoAlCerrar!['id'], 77);
    expect(devueltoAlCerrar!['ref'], '998877');
    expect(pedidos.where((r) => r.method == 'POST'), hasLength(1));
  });

  testWidgets('Ficha _Cobro muestra sello y motivo; botón «Editar cobro» solo si puede_editar y bien en modo noche', (tester) async {
    Future<void> pintarCon(Map<String, dynamic> snap) async {
      final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': snap['id'], 'snapshot': snap});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: ficha,
              contexto: ContextoFicha(
                api: Api(cliente: _servidorDevolverEditar(enEstado: snap)),
                mensajeId: 10,
                miId: 3,
              ),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    await pintarCon(_cobroSnapshot(881, devolucion: _devolucion(puedeEditar: true)));
    expect(find.text('Devuelto para corrección'), findsOneWidget);
    expect(find.text('Devuelto por María: Referencia incompleta'), findsOneWidget);
    expect(find.byKey(const ValueKey('cobro_editar_devuelto')), findsOneWidget);
    expect(find.text('Editar cobro'), findsOneWidget);

    // En modo noche la caja y su texto adaptan los colores sin dejar blanco cegador ni perder contraste
    Apariencia.instancia.ponerModo('nocturno');
    addTearDown(() => Apariencia.instancia.ponerModo('diurno'));
    await pintarCon(_cobroSnapshot(881, devolucion: _devolucion(puedeEditar: true)));
    expect(pal.nocturno, isTrue);
    final textoNoche = tester.widget<Text>(find.text('Devuelto por María: Referencia incompleta'));
    expect(textoNoche.style?.color, isNot(const Color(0xFF92400E)));
    Apariencia.instancia.ponerModo('diurno');
    await tester.pumpWidget(const SizedBox());

    await pintarCon(_cobroSnapshot(882, devolucion: _devolucion(puedeEditar: false)));
    expect(find.text('Devuelto para corrección'), findsOneWidget);
    expect(find.text('Devuelto por María: Referencia incompleta'), findsOneWidget);
    expect(find.byKey(const ValueKey('cobro_editar_devuelto')), findsNothing);
    expect(find.text('Editar cobro'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('MisCobrosPantalla y DetalleCobroPantalla muestran etiqueta, observación y botón «Editar cobro»', (tester) async {
    final e = CobroEstado(
      api: Api(cliente: _servidorDevolverEditar()),
      local: AlmacenEnMemoria(),
      miId: 3,
    );

    await tester.pumpWidget(MaterialApp(home: MisCobrosPantalla(estado: e)));
    await tester.pumpAndSettle();

    expect(find.text('Devuelto para corrección'), findsOneWidget);
    expect(find.text('Devuelto: «Referencia incompleta»'), findsOneWidget);

    await tester.tap(find.text('El Tornillo'));
    await tester.pumpAndSettle();

    expect(find.text('Cobro #77'), findsOneWidget);
    expect(find.text('Devuelto para corrección'), findsOneWidget);
    expect(find.text('Devuelto por María: «Referencia incompleta»'), findsOneWidget);
    expect(find.text('Editar cobro'), findsOneWidget);
    e.dispose();
  });
}
