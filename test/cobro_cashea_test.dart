import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_cashea_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cashea.dart';
import 'package:chat_ghm/pantallas/cobro.dart';
import 'package:chat_ghm/pantallas/cobro_cashea.dart';
import 'package:chat_ghm/pantallas/cobro_cashea_editar_cobranza.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'cobro_remanente_test.dart' show archivosDelCuerpo, camposDelCuerpo;
import 'fase6_cobro_test.dart' show servidorCobro;

// «Cobro por Cashea» de facturas vencidas (app 0.9.40, servidor 42eb9c67 + 66fb605d + d2294595 de `desarrollo-jesus`, sin
// subir a producción el 17 nov 2026): el cliente paga el 40 % y Cashea financia el 60 %. Las rutas son las de
// `api/chat/v1/cobro-cashea/…` (`CobroCasheaController`, con el token). Lo fija también `ChatAppCobroCasheaTest` del
// servidor.

const _tasa = 245.6789;

Map<String, dynamic> _inicio({List<Map<String, dynamic>> abiertos = const [], bool tasaOk = true}) => {
      'ok': true,
      'dias': 60,
      'financia': 60,
      // Sin QR en las pruebas: la imagen no se baja (sale su hueco con el aviso).
      'qr': '',
      'tasa': tasaOk ? {'ok': true, 'valor': _tasa} : {'ok': false, 'valor': null, 'motivo': 'Falta la tasa BCV de hoy: avísale a cobranza.'},
      'bancos': ['Banesco 0134', 'Mercantil 0105'],
      'ultimo_banco': 'Mercantil 0105',
      'es_cobranza': false,
      'max_fotos': 5,
      'v': '1',
      'abiertos': abiertos,
    };

const _clientes = [
  {
    'id': 9,
    'nombre': 'Taller El Tornillo',
    'empresa': '',
    'rif': 'J-40123456-7',
    'telefono': '0414-5550000',
    'vendedor': 'Ana Pérez',
    'deuda': 250,
    'facturas': 3,
    'dias': 120,
    'abierto': null
  },
  {
    'id': 12,
    'nombre': 'Repuestos Ñandú',
    'empresa': '',
    'rif': '',
    'telefono': '',
    'vendedor': 'Ana Pérez',
    'deuda': 80,
    'facturas': 1,
    'dias': 70,
    'abierto': {'id': 77, 'estado': 'iniciado'}
  },
];

/// Las facturas del cliente 9, de la más vieja a la más nueva.
List<Map<String, dynamic>> _facturas() => [
      {'numero': 'ZZB-0101', 'fecha': '2026-06-10', 'vence': '2026-07-20', 'dias': 120, 'saldo': 100, 'disponible': 100, 'reportado': 0},
      {'numero': 'ZZB-0102', 'fecha': '2026-07-05', 'vence': '2026-08-14', 'dias': 95, 'saldo': 95, 'disponible': 90, 'reportado': 5},
      {'numero': 'ZZB-0103', 'fecha': '2026-08-01', 'vence': '2026-09-08', 'dias': 70, 'saldo': 60, 'disponible': 60, 'reportado': 0},
    ];

Map<String, dynamic> _cobro({
  int id = 41,
  String estado = 'iniciado',
  String modalidad = 'completo',
  double monto = 100,
  List<Map<String, dynamic>> facturas = const [
    {'numero': 'ZZB-0101', 'monto': 100},
  ],
  String? orden,
  String? motivo,
  int? registro,
  Map<String, dynamic>? pago,
  bool puedeAnular = true,
}) {
  final p = partesCashea(monto, 60);
  return {
    'id': id,
    'estado': estado,
    'estado_nombre': const {
      'iniciado': 'Iniciado',
      'exitoso': 'Exitoso en Cashea',
      'no_exitoso': 'No se pudo',
      'registrado': 'Cobro registrado',
      'anulado': 'Anulado'
    }[estado],
    'cliente': {'id': 9, 'nombre': 'Taller El Tornillo', 'empresa': '', 'rif': 'J-40123456-7', 'telefono': '0414-5550000'},
    'vendedor': 'Ana Pérez',
    'es_mio': true,
    'modalidad': modalidad,
    'deuda': 250,
    'monto': p.monto,
    'inicial': p.inicial,
    'financiado': p.financiado,
    'facturas': facturas,
    'orden': orden,
    'motivo': motivo,
    'creado': '2026-11-17 15:05:12',
    'exitoso_at': orden == null ? null : '2026-11-17 15:20:00',
    'registro': registro,
    'registro_estado': registro == null ? null : 'registrado',
    'pago': pago,
    'tasa_bcv': _tasa,
    'inicial_bs': (p.inicial * _tasa * 100).round() / 100,
    'puede_anular': puedeAnular && (estado == 'iniciado' || estado == 'exitoso'),
  };
}

/// El servidor del cobro por Cashea: cada paso cambia [cobro], y [pedidos] guarda lo que llegó.
class _Servidor {
  _Servidor({this.inicio});

  final pedidos = <http.Request>[];
  Map<String, dynamic>? inicio;
  Map<String, dynamic> cobro = _cobro();
  http.Response Function(http.Request r)? alIniciar;

  /// Lo que contesta `/autorizar` en lugar del camino feliz (un fallo después de guardar la orden, por ejemplo).
  http.Response Function(http.Request r)? alAutorizar;

  /// Las respuestas de `inicio` (para un servidor de antes: un 404).
  http.Response Function()? inicioComo;

  List<http.Request> postsA(String fin) => [
        for (final r in pedidos)
          if (r.method == 'POST' && r.url.path.endsWith(fin)) r
      ];

  Future<http.Response> responder(http.Request r) async {
    pedidos.add(r);
    final ruta = r.url.path;
    if (r.method == 'GET' && ruta.endsWith('/cobro-cashea/datos')) {
      final q = r.url.queryParameters;
      switch (q['accion']) {
        case 'inicio':
          return inicioComo != null ? inicioComo!() : respuestaJson(inicio ?? _inicio());
        case 'clientes':
          return respuestaJson({'ok': true, 'clientes': _clientes});
        case 'cliente':
          if (q['id'] == '12') {
            return respuestaJson({
              'ok': true,
              'cliente': {'id': 12, 'nombre': 'Repuestos Ñandú', 'deuda': 80, 'abierto': 77, 'financia': 60, 'facturas': []},
            });
          }
          return respuestaJson({
            'ok': true,
            'cliente': {
              'id': 9,
              'nombre': 'Taller El Tornillo',
              'empresa': '',
              'rif': 'J-40123456-7',
              'telefono': '',
              'deuda': 250,
              'abierto': null,
              'financia': 60,
              'facturas': _facturas()
            },
          });
        case 'ver':
          return respuestaJson({'ok': true, 'cobro': q['id'] == '77' ? _cobro(id: 77) : cobro});
        case 'factura':
          return respuestaJson({
            'ok': true,
            'factura': {'numero': q['numero'], 'fecha': '2026-06-10', 'total': 100, 'pagado': 40, 'saldo': 60},
            'lineas': [
              {'producto': 'Aceite 20W50 1 L', 'cantidad': 10, 'precio': 10, 'subtotal': 100},
            ],
            'movimientos': [
              {'titulo': 'Factura', 'fecha': '2026-06-10', 'monto': 100, 'signo': 1, 'cashea': false},
              {'titulo': 'CxC2: Cobro por Cashea', 'fecha': '2026-11-17', 'detalle': 'Registrado', 'monto': 40, 'signo': -1, 'cashea': true},
            ],
          });
      }
    }
    if (r.method == 'POST') {
      final campos = r.headers['content-type']?.startsWith('multipart') == true ? camposDelCuerpo(r) : Uri.splitQueryString(r.body);
      if (ruta.endsWith('/cobro-cashea/iniciar')) {
        if (alIniciar != null) return alIniciar!(r);
        final facturas = [
          for (final e in campos.entries)
            if (e.key.startsWith('facturas[')) e.value
        ];
        final abono = campos['modalidad'] == 'abono';
        final todas = {for (final f in _facturas()) f['numero']: (f['disponible'] as num).toDouble()};
        // Lo de cada factura: `montos[<factura>]` en un abono, todo lo que le queda en un pago completo.
        final cada = {for (final n in facturas) n: abono ? double.parse(campos['montos[$n]']!) : todas[n]!};
        final monto = cada.values.fold<double>(0, (a, x) => a + x);
        cobro = _cobro(modalidad: abono ? 'abono' : 'completo', monto: monto, facturas: [
          for (final n in facturas) {'numero': n, 'monto': cada[n]}
        ]);
        return respuestaJson({'ok': true, 'cobro': cobro});
      }
      if (ruta.endsWith('/exitoso') && !ruta.endsWith('no-exitoso')) {
        cobro = {...cobro, 'estado': 'exitoso', 'estado_nombre': 'Exitoso en Cashea', 'orden': campos['orden']};
        return respuestaJson({'ok': true, 'cobro': cobro});
      }
      if (ruta.endsWith('/no-exitoso') || ruta.endsWith('/anular')) {
        final anular = ruta.endsWith('/anular');
        cobro = {
          ...cobro,
          'estado': anular ? 'anulado' : 'no_exitoso',
          'estado_nombre': anular ? 'Anulado' : 'No se pudo',
          'motivo': campos['motivo'],
          'puede_anular': false
        };
        return respuestaJson({'ok': true, 'cobro': cobro});
      }
      if (ruta.endsWith('/autorizar') && alAutorizar != null) return alAutorizar!(r);
      if (ruta.endsWith('/registrar') || ruta.endsWith('/autorizar')) {
        final efectivo = campos['metodo'] == 'efectivo_bs';
        cobro = {
          ...cobro,
          if (ruta.endsWith('/autorizar')) 'orden': campos['orden'],
          'estado': 'registrado',
          'estado_nombre': 'Cobro registrado',
          'registro': 14801,
          'registro_estado': 'registrado',
          'puede_anular': false,
          'pago': {
            'metodo': campos['metodo'],
            'metodo_nombre': campos['metodo'] == 'efectivo_bs' ? 'Efectivo en bolívares' : 'Transferencia o pago móvil',
            'banco': campos['banco'],
            'ref': campos['ref'],
            'bs': cobro['inicial_bs'],
            'tasa': _tasa,
            'fecha': '2026-11-17',
          },
        };
        return respuestaJson({
          'ok': true,
          'registro': 14801,
          // El proceso normal: queda «Registrado» y cobranza lo verifica y lo procesa (el usuario, 17 nov 2026).
          'procesado': false,
          'aviso': efectivo ? 'Falta que Administración reciba el efectivo.' : '',
          'cobro': cobro,
        });
      }
    }
    return respuestaJson({'ok': false, 'msg': 'Ruta desconocida'}, 404);
  }

  Api api() => Api(cliente: MockClient(responder));
}

Future<void> _tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _teclear(WidgetTester tester, Finder f, String t) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.enterText(f, t);
  await tester.pumpAndSettle();
}

/// Si el botón con esa clave se puede tocar.
bool _activo(WidgetTester tester, String clave) =>
    tester.widget<InkWell>(find.descendant(of: find.byKey(ValueKey(clave)), matching: find.byType(InkWell)).first).onTap != null;

/// La pantalla, en un teléfono alto.
Future<CobroCasheaEstado> _abrir(WidgetTester tester, _Servidor s, {int conv = 0}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final e = CobroCasheaEstado(api: s.api(), conv: conv);
  addTearDown(e.dispose);
  await tester.pumpWidget(MaterialApp(home: CobroCasheaPantalla(api: e.api, conv: conv, estado: e, alVerCobro: (_) {})));
  await tester.pumpAndSettle();
  return e;
}

/// Espera a que salga [ruta] (el comprobante se lee del disco: eso pasa en tiempo real, no en el de la prueba).
Future<void> _esperarEnvio(WidgetTester tester, _Servidor s, CobroCasheaEstado e, String ruta) async {
  for (var i = 0; i < 40 && (s.postsA(ruta).isEmpty || e.enviando); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Hasta el formulario de la orden y la inicial de un cobro recién iniciado por $100 (la ZZB-0101 completa).
Future<CobroCasheaEstado> _hastaAutorizar(WidgetTester tester, _Servidor s) async {
  final e = await _abrir(tester, s);
  await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
  await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
  await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
  await _tocar(tester, find.byKey(const ValueKey('cz_si_iniciar')));
  await _tocar(tester, find.byKey(const ValueKey('cz_salio')));
  return e;
}

/// Un PDF de mentira (una imagen de mentira no se decodifica en la prueba).
File _pdf() {
  final carpeta = Directory.systemTemp.createTempSync('cashea');
  addTearDown(() => carpeta.deleteSync(recursive: true));
  return File('${carpeta.path}/comprobante.pdf')..writeAsBytesSync([37, 80, 68, 70]);
}

void main() {
  group('Las cuentas (las mismas del servidor)', () {
    test('el 40/60: Cashea el 60 % a céntimos y el cliente el resto', () {
      final a = partesCashea(110, 60);
      expect((a.monto, a.inicial, a.financiado), (110.0, 44.0, 66.0));
      final b = partesCashea(100.01, 60);
      expect(b.financiado, 60.01, reason: '60,006 se redondea a 60,01');
      expect(b.inicial, 40.0, reason: 'la inicial es lo que queda: 100,01 − 60,01');
      expect(partesCashea(-5, 60).monto, 0);
    });

    test('el N.º de orden: 9 dígitos o más; varias, con «/»', () {
      expect(ordenCasheaValida.hasMatch('123456789'), isTrue);
      expect(ordenCasheaValida.hasMatch('123456789/987654321'), isTrue);
      expect(ordenCasheaValida.hasMatch('12345678'), isFalse);
      expect(ordenCasheaValida.hasMatch('123456789/'), isFalse);
      expect(ordenCasheaValida.hasMatch('12345678a9'), isFalse);
    });

    test('`inicio`: un 200 sin `financia` no es del cobro por Cashea', () {
      expect(InicioCashea.deServidor({'ok': true, 'recientes': []}), isNull, reason: 'el `inicio` del cobro de siempre');
      expect(InicioCashea.deServidor({'ok': false, 'financia': 60}), isNull);
      final i = InicioCashea.deServidor(_inicio())!;
      expect((i.dias, i.financia, i.paga, i.tasaOk, i.tasa, i.maxFotos), (60, 60, 40, true, _tasa, 5));
      expect(i.bancos, ['Banesco 0134', 'Mercantil 0105']);
      expect(InicioCashea.deServidor(_inicio(tasaOk: false))!.sinTasa, 'Falta la tasa BCV de hoy: avísale a cobranza.');
    });
  });

  group('Elegir las facturas', () {
    Future<CobroCasheaEstado> conCliente() async {
      final e = CobroCasheaEstado(api: _Servidor().api());
      await e.preparar();
      expect((await e.abrirCliente(9)).error, isNull);
      return e;
    }

    test('ninguna viene marcada; un toque elige SOLO esa, y otro toque a la misma la quita', () async {
      final e = await conCliente();
      expect(e.elegidas, isEmpty);
      expect(e.errorMonto, 'Elige al menos una factura.');
      e.tocarFactura('ZZB-0101');
      expect(e.elegidas, ['ZZB-0101']);
      e.tocarFactura('ZZB-0102');
      expect(e.elegidas, ['ZZB-0102'], reason: 'sin «varias», tocar otra cambia a esa sola');
      e.tocarFactura('ZZB-0102');
      expect(e.elegidas, isEmpty);
    });

    test('mantener presionada entra en «varias», y ahí cada toque suma o quita', () async {
      final e = await conCliente();
      e.tocarFactura('ZZB-0101');
      e.presionarFactura('ZZB-0103');
      expect(e.varias, isTrue);
      expect(e.elegidas, ['ZZB-0101', 'ZZB-0103']);
      e.tocarFactura('ZZB-0102');
      expect(e.elegidas, ['ZZB-0101', 'ZZB-0103', 'ZZB-0102']);
      expect(e.sumaMarcadas, 250);
      e.tocarFactura('ZZB-0101');
      expect(e.elegidas, ['ZZB-0103', 'ZZB-0102']);
      expect([for (final f in e.marcadas) f.numero], ['ZZB-0102', 'ZZB-0103'], reason: 'marcadas va de la más vieja a la más nueva');
    });

    test('el abono de UNA factura: el campo grande, sin pasar de lo que le queda', () async {
      final e = await conCliente();
      e.tocarFactura('ZZB-0101');
      e.ponerModo('abono');
      expect((e.unica?.numero, e.porFactura), ('ZZB-0101', false));
      expect(e.errorMonto, 'Escribe cuánto va a abonar.');
      expect(e.algoEscrito, isFalse);
      e.ponerMontoDe('ZZB-0101', '1.100,00');
      expect(e.errorMonto, r'No puede pasar de lo que queda de la factura: $100,00.', reason: '«1.100,00» son mil cien');
      expect(e.partes.monto, 0, reason: 'con error, el 40/60 queda en cero');
      e.ponerMontoDe('ZZB-0101', '40');
      expect(e.errorMonto, '');
      expect((e.partes.inicial, e.partes.financiado), (16.0, 24.0));
      e.ponerModo('completo');
      expect(e.montoElegido, 100);
    });

    test('el abono de VARIAS: lo de cada una, el total es la suma, y no se pierde al quitar y poner', () async {
      final e = await conCliente();
      e.tocarFactura('ZZB-0101');
      e.presionarFactura('ZZB-0102');
      e.ponerModo('abono');
      expect((e.unica, e.porFactura), (null, true));
      expect(e.errorMonto, 'Escribe cuánto abona a la factura ZZB-0101.');
      e.ponerMontoDe('ZZB-0101', '150');
      expect(e.pasaDe(e.marcadas.first), isTrue);
      expect(e.errorMonto, r'A la factura ZZB-0101 no se le puede abonar más de $100,00.');
      e.abonarTodo(e.marcadas.first);
      expect(e.montos['ZZB-0101'], '100,00', reason: '«Todo» la llena con lo que le queda');
      expect(e.errorMonto, 'Escribe cuánto abona a la factura ZZB-0102.');
      e.ponerMontoDe('ZZB-0102', '10');
      expect(e.errorMonto, '');
      expect(e.montoElegido, 110);
      expect((e.partes.inicial, e.partes.financiado), (44.0, 66.0), reason: 'el 40/60 sobre la suma');
      // Quitar la 0102 y volverla a poner: lo tecleado sigue ahí.
      e.tocarFactura('ZZB-0102');
      expect(e.unica?.numero, 'ZZB-0101');
      e.tocarFactura('ZZB-0102');
      expect(e.montos['ZZB-0102'], '10');
      expect(e.montoElegido, 110);
    });
  });

  group('El botón de «Registrar un cobro»', () {
    /// El cobro de siempre ([servidorCobro]) más [cashea] para lo de `cobro-cashea`.
    Api combinada(Future<http.Response> Function(http.Request r) cashea) {
      final base = servidorCobro();
      return Api(
        cliente: MockClient((r) async {
          if (r.url.path.contains('/cobro-cashea/')) return cashea(r);
          final copia = http.Request(r.method, r.url)
            ..headers.addAll(r.headers)
            ..bodyBytes = r.bodyBytes;
          return http.Response.fromStream(await base.send(copia));
        }),
      );
    }

    Future<void> abrirCobroCon(WidgetTester tester, Api api) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: CobroPantalla(api: api, local: AlmacenEnMemoria(), miId: 3)));
      await tester.pumpAndSettle();
    }

    testWidgets('sale arriba, amarillo, si el servidor sabe del cobro por Cashea; y abre sus pasos', (tester) async {
      final s = _Servidor();
      await abrirCobroCon(tester, combinada(s.responder));
      expect(find.byKey(const ValueKey('cobro_cashea')), findsOneWidget);
      expect(find.text('Cobro por Cashea'), findsOneWidget);
      expect(find.text('Facturas en Bs vencidas hace más de 60 días'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const ValueKey('cobro_cashea'))).dy, lessThan(tester.getTopLeft(find.byType(TextField).first).dy),
          reason: 'arriba del buscador, como la web');

      await _tocar(tester, find.byKey(const ValueKey('cobro_cashea')));
      expect(find.byType(CobroCasheaPantalla), findsOneWidget);
      expect(find.text('Taller El Tornillo'), findsOneWidget);
      expect(s.pedidos.where((r) => r.url.queryParameters['accion'] == 'inicio').length, 1, reason: 'el `inicio` del botón no se pide otra vez');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('un servidor de antes (404) o quien no cobra en CxC2 (403): no sale', (tester) async {
      for (final status in [404, 403]) {
        await abrirCobroCon(tester, combinada((r) async => respuestaJson({'ok': false, 'msg': 'No tienes permiso para registrar cobros en CxC2.'}, status)));
        expect(find.byKey(const ValueKey('cobro_cashea')), findsNothing, reason: 'con $status');
        expect(find.text('Con deuda: 1'), findsOneWidget, reason: 'el cobro de siempre sigue igual');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('el cobro de siempre (su `inicio` no trae `financia`) no lo enseña', (tester) async {
      await abrirCobroCon(tester, Api(cliente: servidorCobro()));
      expect(find.byKey(const ValueKey('cobro_cashea')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Los pasos', () {
    testWidgets('los clientes: «En curso», la búsqueda sin acentos y el que ya tiene un proceso abierto', (tester) async {
      final s = _Servidor(
          inicio: _inicio(abiertos: [
        {'id': 77, 'estado': 'iniciado', 'cliente': 'Repuestos Ñandú', 'vendedor': 'Ana Pérez', 'monto': 80, 'inicial': 32, 'financiado': 48, 'registro': null},
      ]));
      await _abrir(tester, s);
      expect(find.text('En curso'), findsOneWidget);
      expect(find.text('Esperando la compra en Cashea'), findsOneWidget);
      expect(find.text('2 clientes'), findsOneWidget);
      expect(find.text(r'$330,00 vencido'), findsOneWidget);
      expect(find.text('3 facturas · vencida hace 120 días'), findsOneWidget);
      expect(find.text('Cobro por Cashea en curso'), findsOneWidget, reason: 'Ñandú ya tiene el #77');

      await _teclear(tester, find.byKey(const ValueKey('cz_buscar')), 'nandu');
      expect(find.text('1 cliente'), findsOneWidget);
      expect(find.byKey(const ValueKey('cz_cliente_9')), findsNothing);
      await _teclear(tester, find.byKey(const ValueKey('cz_buscar')), 'zzz');
      expect(find.text('Nadie coincide con «zzz»'), findsOneWidget);
      await _teclear(tester, find.byKey(const ValueKey('cz_buscar')), '');

      // Abrir a quien ya tiene un proceso lleva a ese proceso, en el paso donde va.
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_12')));
      expect(find.text('El cliente compra en Cashea por'), findsOneWidget);
      expect(find.text(r'Cobro por Cashea #77 · iniciado el 17 nov 2026 a las 3:05 p. m. · cobranza ya está avisada.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('de principio a fin: elegir, abonar, iniciar, el QR, la orden, la inicial y el resumen', (tester) async {
      final s = _Servidor();
      final e = await _abrir(tester, s, conv: 55);
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));

      // Ninguna viene marcada: no se puede iniciar.
      expect(find.text('Elige las facturas que paga'), findsOneWidget);
      expect(find.text('Elige al menos una factura.'), findsOneWidget);
      expect(_activo(tester, 'cz_iniciar'), isFalse);
      expect(find.text('Venció el 20 jul 2026 · hace 120 días'), findsOneWidget);
      expect(find.text(r'$5,00 en revisión'), findsOneWidget);

      // Un toque: solo esa.
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      expect(find.text('Las facturas elegidas suman'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_inicial'))).data, r'$40,00');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_financiado'))).data, r'$60,00');
      expect(find.text('Bs 9.827,16 a tasa BCV 245,6789'), findsOneWidget, reason: 'la inicial también en Bs, a la BCV de hoy');
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0102')));
      expect(e.elegidas, ['ZZB-0102']);

      // Mantener presionada: varias.
      await tester.ensureVisible(find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      await tester.longPress(find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      await tester.pumpAndSettle();
      expect(e.elegidas, ['ZZB-0102', 'ZZB-0101']);
      expect(find.text('Eligiendo varias: toca para sumar o quitar. Una factura en divisa no entra: se cobra aparte.'), findsOneWidget);
      expect(find.text('Listo'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_inicial'))).data, r'$76,00');

      // El abono con varias: un campo en cada factura elegida, y el 40/60 sobre la suma.
      await _tocar(tester, find.byKey(const ValueKey('cz_modo_abono')));
      expect(find.byKey(const ValueKey('cz_abono')), findsNothing, reason: 'con varias, el campo grande desaparece');
      expect(find.text('Escribe en cada factura cuánto abona.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_abono_total'))).data, r'$0,00');
      expect(find.text('Abona a esta'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('cz_monto_ZZB-0103')), findsNothing, reason: 'solo las elegidas llevan campo');
      await _teclear(tester, find.byKey(const ValueKey('cz_monto_ZZB-0101')), '150');
      expect(find.text(r'A la factura ZZB-0101 no se le puede abonar más de $100,00.'), findsOneWidget, reason: 'el error, en el pie');
      expect(_activo(tester, 'cz_iniciar'), isFalse);
      await _tocar(tester, find.byKey(const ValueKey('cz_todo_ZZB-0101')));
      expect(tester.widget<TextField>(find.byKey(const ValueKey('cz_monto_ZZB-0101'))).controller!.text, '100,00');
      await _teclear(tester, find.byKey(const ValueKey('cz_monto_ZZB-0102')), '10');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_abono_total'))).data, r'$110,00');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_inicial'))).data, r'$44,00');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cz_financiado'))).data, r'$66,00');
      expect(_activo(tester, 'cz_iniciar'), isTrue);

      // Iniciar pregunta antes.
      await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
      expect(find.text('¿Desea iniciar el proceso de cobro de Cashea?'), findsOneWidget);
      expect(s.postsA('/iniciar'), isEmpty);
      await _tocar(tester, find.byKey(const ValueKey('cz_todavia_no')));
      expect(find.text('¿Desea iniciar el proceso de cobro de Cashea?'), findsNothing);
      await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
      await _tocar(tester, find.byKey(const ValueKey('cz_si_iniciar')));
      final ini = Uri.splitQueryString(s.postsA('/iniciar').single.body);
      expect(ini['contact_id'], '9');
      expect(ini['modalidad'], 'abono');
      expect(ini['montos[ZZB-0101]'], '100.00');
      expect(ini['montos[ZZB-0102]'], '10.00');
      expect(ini.containsKey('monto'), isFalse, reason: 'con `montos`, el servidor no reparte');
      expect([ini['facturas[0]'], ini['facturas[1]']], ['ZZB-0101', 'ZZB-0102'], reason: 'los números elegidos, de la más vieja a la más nueva');
      expect(ini['origen'], 'chat');
      expect(ini['conv'], '55');

      // En curso: el QR (sin imagen en la prueba: su hueco) y lo que hay que hacer.
      expect(find.text('No se pudo cargar el QR. Revisa la señal.'), findsOneWidget);
      expect(find.text('El cliente compra en Cashea por'), findsOneWidget);
      expect(find.text('Anular este cobro'), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cz_qr')));
      expect(find.text('Escanea y paga'), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cz_atras')));
      expect(find.text('El cliente compra en Cashea por'), findsOneWidget);

      // «Salió en Cashea»: la orden y la inicial en un solo formulario (17 nov 2026).
      await _tocar(tester, find.byKey(const ValueKey('cz_salio')));
      expect(find.text('Registrar el cobro'), findsWidgets);
      expect(find.text('Compra en Cashea'), findsOneWidget);
      expect(find.text('Escribe el número de orden de Cashea: solo números, 9 o más.'), findsOneWidget);
      expect(_activo(tester, 'cz_registrar'), isFalse);
      await _teclear(tester, find.byKey(const ValueKey('cz_orden')), '12345678');
      expect(find.text('Escribe el número de orden de Cashea: solo números, 9 o más.'), findsOneWidget, reason: 'son 9 dígitos o más');
      await _teclear(tester, find.byKey(const ValueKey('cz_orden')), '123 456 789');
      expect(find.text('Elige cómo pagó la inicial.'), findsOneWidget);
      expect(s.postsA('/41/exitoso'), isEmpty, reason: 'el paso suelto de la orden ya no se usa');
      await _tocar(tester, find.byKey(const ValueKey('cz_metodo_transferencia')));
      expect(e.banco, 'Mercantil 0105', reason: 'la última cuenta, ya elegida');
      await _teclear(tester, find.byKey(const ValueKey('cz_ref')), '12345');
      expect(find.text('La referencia son de 6 a 12 dígitos.'), findsOneWidget);
      await _teclear(tester, find.byKey(const ValueKey('cz_ref')), '123456');
      expect(find.text('Falta la foto del comprobante.'), findsOneWidget);
      expect(_activo(tester, 'cz_registrar'), isFalse);
      e.agregarFotos([_pdf()]);
      await tester.pumpAndSettle();
      await _teclear(tester, find.byKey(const ValueKey('cz_nota')), 'Pagó la esposa');
      expect(_activo(tester, 'cz_registrar'), isTrue);
      // El comprobante se lee del disco: eso pasa en tiempo real, no en el de la prueba.
      await tester.ensureVisible(find.byKey(const ValueKey('cz_registrar')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('cz_registrar')), matching: find.text('Registrar el cobro')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cz_registrar')));
      await _esperarEnvio(tester, s, e, '/41/autorizar');
      final reg = s.postsA('/41/autorizar').single;
      final campos = camposDelCuerpo(reg);
      expect(campos['orden'], '123456789', reason: 'sin espacios');
      expect(campos['metodo'], 'transferencia');
      expect(campos['banco'], 'Mercantil 0105');
      expect(campos['ref'], '123456');
      expect(campos['tasa'], '245.6789', reason: 'la tasa de `inicio`, tal cual');
      expect(campos['nota'], 'Pagó la esposa');
      expect(archivosDelCuerpo(reg), 1);

      // El resumen: queda registrado, y cobranza lo verifica y lo procesa.
      expect(find.text('Cobro #14801 registrado'), findsOneWidget);
      expect(find.text('Cobranza lo verifica y lo procesa.'), findsOneWidget);
      expect(find.text('Resumen del cobro'), findsOneWidget);
      expect(find.text('Cobro por Cashea #41 · orden 123456789'), findsOneWidget);
      expect(find.text('Abono'), findsOneWidget);
      expect(find.text('Transferencia o pago móvil'), findsOneWidget);
      expect(find.text('Mercantil 0105 · ref. 123456'), findsOneWidget);
      expect(find.text('Orden 123456789'), findsOneWidget);
      expect(find.text('Ver el cobro'), findsOneWidget);

      // El «atrás» del final vuelve a los clientes, no a los pasos ya cerrados.
      await _tocar(tester, find.byKey(const ValueKey('cz_atras')));
      expect(find.byKey(const ValueKey('cz_buscar')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('con efectivo: queda registrado, Administración lo recibe y cobranza lo procesa', (tester) async {
      final s = _Servidor();
      final e = await _hastaAutorizar(tester, s);
      await _teclear(tester, find.byKey(const ValueKey('cz_orden')), '987654321');
      await _tocar(tester, find.byKey(const ValueKey('cz_metodo_efectivo')));
      expect(find.text('Falta la foto de los billetes o del recibo.'), findsOneWidget);
      e.agregarFotos([_pdf()]);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('cz_registrar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cz_registrar')));
      await _esperarEnvio(tester, s, e, '/41/autorizar');
      final campos = camposDelCuerpo(s.postsA('/41/autorizar').single);
      expect((campos['orden'], campos['metodo'], campos['banco'], campos['ref']), ('987654321', 'efectivo_bs', '', ''));
      expect(find.text('Cobro #14801 registrado'), findsOneWidget);
      expect(find.text('Administración recibe el efectivo; después cobranza lo verifica y lo procesa.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('si el registro falla con la orden ya guardada, el formulario pasa a solo la inicial y no pierde lo llenado', (tester) async {
      final s = _Servidor();
      s.alAutorizar = (r) {
        // El servidor guardó la orden, pero el cobro de CxC2 no salió.
        s.cobro = {...s.cobro, 'estado': 'exitoso', 'estado_nombre': 'Exitoso en Cashea', 'orden': '123456789'};
        return respuestaJson({'ok': false, 'msg': 'CxC2 no aceptó el cobro.'}, 422);
      };
      final e = await _hastaAutorizar(tester, s);
      await _teclear(tester, find.byKey(const ValueKey('cz_orden')), '123456789');
      await _tocar(tester, find.byKey(const ValueKey('cz_metodo_transferencia')));
      await _teclear(tester, find.byKey(const ValueKey('cz_ref')), '123456');
      e.agregarFotos([_pdf()]);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('cz_registrar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cz_registrar')));
      await _esperarEnvio(tester, s, e, '/41/autorizar');
      expect(find.text('CxC2 no aceptó el cobro.'), findsOneWidget);
      expect(s.pedidos.where((r) => r.url.queryParameters['accion'] == 'ver').length, greaterThanOrEqualTo(2), reason: 'pide `ver` después del fallo');
      // Ya salió en Cashea: solo la inicial, con lo que se había llenado.
      expect(find.byKey(const ValueKey('cz_orden')), findsNothing);
      expect(find.text('Registrar el cobro'), findsWidgets);
      expect(find.text('Salió en Cashea · orden 123456789'), findsOneWidget);
      expect((e.metodo, e.banco, e.ref, e.fotos.length), ('transferencia', 'Mercantil 0105', '123456', 1));
      expect(_activo(tester, 'cz_registrar'), isTrue);
      // El aviso del error tapa el pie mientras se ve; en el teléfono se va solo.
      ScaffoldMessenger.of(tester.element(find.byType(CobroCasheaPantalla))).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cz_registrar')));
      await _esperarEnvio(tester, s, e, '/41/registrar');
      expect(camposDelCuerpo(s.postsA('/41/registrar').single).containsKey('orden'), isFalse);
      expect(find.text('Cobro #14801 registrado'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«No se pudo»: un motivo frecuente llena el campo, y cierra el proceso', (tester) async {
      final s = _Servidor();
      await _abrir(tester, s);
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0103')));
      await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
      await _tocar(tester, find.byKey(const ValueKey('cz_si_iniciar')));
      final completo = Uri.splitQueryString(s.postsA('/iniciar').single.body);
      expect(completo['modalidad'], 'completo');
      expect(completo.keys.where((x) => x.startsWith('monto')), isEmpty, reason: 'en pago completo no van montos');

      await _tocar(tester, find.byKey(const ValueKey('cz_no_se_pudo')));
      expect(find.text('¿Qué pasó?'), findsOneWidget);
      expect(_activo(tester, 'cz_guardar_motivo'), isFalse);
      await _tocar(tester, find.text('No le alcanzó el cupo'));
      expect(_activo(tester, 'cz_guardar_motivo'), isTrue);
      await _tocar(tester, find.byKey(const ValueKey('cz_guardar_motivo')));
      expect(Uri.splitQueryString(s.postsA('/41/no-exitoso').single.body)['motivo'], 'No le alcanzó el cupo');
      expect(find.text('No se pudo en Cashea'), findsWidgets);
      expect(find.textContaining('Las facturas siguen debiendo'), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cz_volver')));
      expect(find.byKey(const ValueKey('cz_buscar')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«Anular»: con su motivo escrito', (tester) async {
      final s = _Servidor();
      await _abrir(tester, s);
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
      await _tocar(tester, find.byKey(const ValueKey('cz_si_iniciar')));
      await _tocar(tester, find.byKey(const ValueKey('cz_anular')));
      expect(find.text('¿Por qué se anula?'), findsOneWidget);
      await _teclear(tester, find.byKey(const ValueKey('cz_motivo')), 'Se inició con el monto equivocado');
      await _tocar(tester, find.byKey(const ValueKey('cz_guardar_motivo')));
      expect(Uri.splitQueryString(s.postsA('/41/anular').single.body)['motivo'], 'Se inició con el monto equivocado');
      expect(find.text('Cobro anulado'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('al iniciar, si el cliente ya tenía un proceso abierto, se avisa y se abre ese', (tester) async {
      final s = _Servidor()
        ..alIniciar = (r) =>
            respuestaJson({'ok': false, 'msg': 'Este cliente ya tiene un cobro por Cashea abierto (#77): termínalo o anúlalo antes.', 'abierto': 77}, 422);
      await _abrir(tester, s);
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      await _tocar(tester, find.byKey(const ValueKey('cz_iniciar')));
      await _tocar(tester, find.byKey(const ValueKey('cz_si_iniciar')));
      expect(find.text('Este cliente ya tiene un cobro por Cashea abierto (#77): termínalo o anúlalo antes.'), findsOneWidget);
      expect(find.textContaining('Cobro por Cashea #77'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sin tasa BCV de hoy no se inicia, y dice por qué', (tester) async {
      await _abrir(tester, _Servidor(inicio: _inicio(tasaOk: false)));
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
      await _tocar(tester, find.byKey(const ValueKey('cz_elegir_ZZB-0101')));
      expect(_activo(tester, 'cz_iniciar'), isFalse);
      expect(find.text('Falta la tasa BCV de hoy: avísale a cobranza.'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«Ver qué compró»: la hoja de la factura, y sus movimientos de Cashea con la C', (tester) async {
      final s = _Servidor();
      await _abrir(tester, s);
      await _tocar(tester, find.byKey(const ValueKey('cz_cliente_9')));
      await _tocar(tester, find.byKey(const ValueKey('cz_ver_ZZB-0101')));
      final pedido = s.pedidos.lastWhere((r) => r.url.queryParameters['accion'] == 'factura');
      expect(pedido.url.queryParameters['cliente'], '9');
      expect(pedido.url.queryParameters['numero'], 'ZZB-0101');
      expect(find.text('Factura ZZB-0101'), findsOneWidget);
      expect(find.text('Aceite 20W50 1 L'), findsOneWidget);
      await _tocar(tester, find.text('Movimientos'));
      expect(find.byKey(const ValueKey('mov_cashea')), findsOneWidget, reason: 'solo el de Cashea lleva el fondo y la pastilla');
      expect(find.descendant(of: find.byKey(const ValueKey('mov_cashea')), matching: find.byType(PastillaCashea)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('La C de Cashea en la ficha del cobro', () {
    Map<String, dynamic> cobroChat(int id, {double cashea = 0, String? orden}) => {
          'id': id,
          'existe': true,
          'clase': 'cobro',
          'estado': 'registrado',
          'estado_label': 'Registrado',
          'cliente': {'id': 9, 'nombre': 'Taller El Tornillo'},
          'metodo': 'transferencia',
          'metodo_label': cashea > 0 ? 'Transferencia o pago móvil (inicial) + Cashea' : 'Transferencia o pago móvil',
          'banco': 'Mercantil 0105',
          'monto_bs': 10808.87,
          'tasa': _tasa,
          'tasa_tipo': 'bcv',
          'total_usd': 110,
          'ref': '123456',
          'fecha_pago': '2026-11-17',
          'facturas': [
            {'numero': 'ZZB-0101', 'monto': 100},
            {'numero': 'ZZB-0102', 'monto': 10},
          ],
          'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
          'registrado_en': '2026-11-17 15:30:00',
          'verificado': null,
          'procesado': null,
          'fotos': 0,
          'eliminacion': null,
          'cashea_usd': cashea,
          'cashea_cobro_id': cashea > 0 ? 41 : null,
          'cashea_orden': orden,
        };

    Future<void> pintar(WidgetTester tester, Map<String, dynamic> s) async {
      final api = Api(
          cliente: MockClient((r) async => respuestaJson({
                'ok': true,
                'cobros': {'${s['id']}': s},
                'puede_cxc2': false
              })));
      final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': s['id'], 'snapshot': s});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 9)))),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    testWidgets('con `cashea_usd`: la pastilla en la cabecera y el sello con lo que financia y la orden', (tester) async {
      await pintar(tester, cobroChat(14801, cashea: 66, orden: '123456789'));
      expect(find.byType(PastillaCashea), findsOneWidget);
      expect(find.byType(SelloCobroCashea), findsOneWidget);
      expect(find.text(r'Cobro por Cashea · Cashea financia $66,00 · orden 123456789', findRichText: true), findsOneWidget);
      expect(find.text('Transferencia o pago móvil (inicial) + Cashea a Mercantil 0105 · BCV 245,68'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('un cobro de siempre (o de un servidor de antes, sin la clave) no la lleva', (tester) async {
      await pintar(tester, cobroChat(14802));
      expect(find.byType(PastillaCashea), findsNothing);
      expect(find.byType(SelloCobroCashea), findsNothing);
      final sinClave = cobroChat(14803)..remove('cashea_usd');
      await pintar(tester, sinClave);
      expect(find.byType(PastillaCashea), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  test('el snapshot de la ficha se lee entero (por si cambia la forma)', () {
    expect(jsonEncode(CobroCashea.deServidor(_cobro(estado: 'registrado', registro: 14801, orden: '123456789')).facturas.map((f) => f.numero).toList()),
        '["ZZB-0101"]');
    final k = CobroCashea.deServidor(_cobro(estado: 'exitoso', orden: '123456789'));
    expect((k.estado, k.orden, k.registro, k.puedeAnular, k.clienteRif), ('exitoso', '123456789', null, true, 'J-40123456-7'));
  });

  group(r'Inicial flexible (%, $ y Bs con 7 decimales), corrección y edición de Cobranza', () {
    test(r'calcula inicial exacta con hasta 7 decimales en %, $ y Bs', () {
      const total = 912.0;
      const tasa = 559.254;
      // En Bs: Bs 283.751,12 / 559,254 = $507,3743237 -> redondeado $507,37 (55,6331 % exacto) y Bs exactos conservados.
      final enBs = calcularInicialCashea(
        total,
        EstadoInicialCashea(modo: 'otro', tipo: 'bs', valor: '283.751,12'),
        tasa: tasa,
      );
      expect(enBs.valido, isTrue);
      expect(enBs.bs, 283751.12);
      expect(enBs.inicial, 507.37);
      expect(enBs.financiado, 404.63);
      expect(enBs.inicialExacto, closeTo(507.3743237, 0.000001));

      // En % con 6 decimales: 55,6331495 % de $912 => Bs 283.751,12 exactos.
      final enPct = calcularInicialCashea(
        total,
        EstadoInicialCashea(modo: 'otro', tipo: 'pct', valor: '55,6331495'),
        tasa: tasa,
      );
      expect(enPct.valido, isTrue);
      expect(enPct.bs, 283751.12);
      expect(enPct.inicial, 507.37);
      expect(enPct.financiado, 404.63);
      expect(
        camposInicialParaServidor(EstadoInicialCashea(modo: 'otro', tipo: 'pct', valor: '55,6331495')),
        {'inicial_pct': '55.6331495'},
      );
      expect(
        camposInicialParaServidor(EstadoInicialCashea(modo: 'otro', tipo: 'usd', valor: '507,3743237'), montoRef: total),
        {'inicial_usd': '507.3743237'},
      );
      expect(
        camposInicialParaServidor(EstadoInicialCashea(modo: 'otro', tipo: 'bs', valor: '283.751,12'), montoRef: total, tasa: tasa),
        {'inicial_bs': '283751.12'},
      );
    });

    testWidgets('CobroPantalla(editarId) abre la corrección nativa de Cashea y envía POST /cobro-cashea/{id}/corregir', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final enviados = <http.Request>[];
      final casheaDevuelto = {
        ..._cobro(
          id: 41,
          estado: 'registrado',
          registro: 14801,
          orden: '123456789',
          pago: {
            'metodo': 'transferencia',
            'metodo_nombre': 'Transferencia o pago móvil',
            'banco': 'Mercantil 0105',
            'ref': '123456',
            'bs': 9827.16,
            'tasa': _tasa,
            'fecha': '2026-11-17',
          },
        ),
        'inicial_pct': 40,
        'inicial_modo': 'pct',
        'fotos_existentes': 2,
        'devolucion': {
          'activa': true,
          'por': 'Lismaury',
          'fecha': '17/11/2026',
          'obs': 'Pagó 60 % de inicial en Cashea',
          'puede_editar': true,
        },
      };

      final api = Api(
        cliente: MockClient((r) async {
          enviados.add(r);
          if (r.url.path.endsWith('/ajax/cobro') && r.url.queryParameters['accion'] == 'para_editar') {
            return respuestaJson({
              'ok': true,
              'inicio': {'ok': true, 'hoy': '2026-11-17', 'minima': '2026-11-10', 'tasas': {}, 'negociacion': {}},
              'datos_cliente': {'deuda': 250, 'facturas': []},
              'cobro': {
                'id': 14801,
                'cliente': {'id': 9, 'nombre': 'Taller El Tornillo'},
                'metodo': 'transferencia',
                'monto': 9827.16,
                'fecha': '2026-11-17',
                'tasa': _tasa,
                'tasa_tipo': 'bcv',
                'banco': 'Mercantil 0105',
                'ref': '123456',
                'reparto': [
                  {'numero': 'ZZB-0101', 'monto': 100},
                ],
                'fotos_existentes': 2,
                'cashea_cobro_id': 41,
                'cashea': casheaDevuelto,
                'devolucion': casheaDevuelto['devolucion'],
              },
            });
          }
          if (r.url.path.endsWith('/cobro-cashea/datos') && r.url.queryParameters['accion'] == 'inicio') {
            return respuestaJson(_inicio());
          }
          if (r.method == 'POST' && r.url.path.endsWith('/cobro-cashea/41/corregir')) {
            return respuestaJson({
              'ok': true,
              'id': 14801,
              'registro': 14801,
              'editado': true,
              'msg': 'Cobro Cashea corregido.',
              'cobro': {...casheaDevuelto, 'inicial': 60, 'financiado': 40, 'inicial_pct': 60},
              'ficha': {'id': 14801, 'existe': true, 'estado': 'registrado', 'cashea_usd': 40, 'cashea_inicial_usd': 60, 'cashea_inicial_pct': 60},
            });
          }
          return respuestaJson({'ok': false}, 404);
        }),
      );

      Map<String, dynamic>? fichaDevuelta;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                fichaDevuelta = await abrirCobro(c, api: api, local: AlmacenEnMemoria(), miId: 3, editarId: 14801);
              },
              child: const Text('Editar Cashea'),
            ),
          ),
        ),
      ));

      await _tocar(tester, find.text('Editar Cashea'));
      expect(find.byType(CobroCasheaPantalla), findsOneWidget);
      expect(find.textContaining('Devuelto por Lismaury'), findsOneWidget);
      expect(find.textContaining('Pagó 60 % de inicial en Cashea'), findsOneWidget);

      await _tocar(tester, find.byKey(const ValueKey('cz_cor_ini_modo_60')));
      await _tocar(tester, find.byKey(const ValueKey('cz_corregir_guardar')));

      final post = enviados.singleWhere((r) => r.method == 'POST' && r.url.path.endsWith('/cobro-cashea/41/corregir'));
      final body = Uri.splitQueryString(post.body);
      expect(body['inicial_pct'], '60');
      expect(body['orden'], '123456789');
      expect(body['ref'], '123456');
      expect(fichaDevuelta?['cashea_inicial_pct'], 60);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Cobranza edita un cobro Cashea en modo Otro -> Bs y envía motivo obligatorio', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final enviados = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          enviados.add(r);
          if (r.url.path.endsWith('/cobro-cashea/datos') && r.url.queryParameters['accion'] == 'para_editar_cobranza') {
            return respuestaJson({
              'ok': true,
              'inicial_min_pct': 40,
              'inicial_max_pct': 90,
              'bancos': ['Mercantil 0105', 'Banesco 0134'],
              'registro': {
                'id': 14801,
                'cashea_cobro_id': 41,
                'estado': 'registrado',
                'cliente': 'Taller El Tornillo',
                'vendedor': 'Ana Pérez',
                'total_usd': 912.0,
                'inicial_usd': 364.8,
                'inicial_exacto': 364.8,
                'inicial_pct': 40.0,
                'inicial_modo': 'pct',
                'cashea_usd': 547.2,
                'financiado_pct': 60.0,
                'monto_bs': 203955.86,
                'tasa': 559.254,
                'metodo': 'transferencia',
                'banco': 'Mercantil 0105',
                'ref': '123456',
                'fecha': '2026-11-17',
                'orden': '123456789',
                'nota': '',
              },
              'historial': [
                {
                  'id': 1,
                  'accion': 'registrar',
                  'titulo': 'Registrado',
                  'resumen': 'Inicial 40 %',
                  'motivo': '',
                  'quien': 'Ana Pérez',
                  'fecha_fmt': '17/11/2026',
                  'tono': 'gris',
                },
              ],
            });
          }
          if (r.method == 'POST' && r.url.path.endsWith('/cobro-cashea/registro/14801/editar')) {
            return respuestaJson({
              'ok': true,
              'msg': 'Cobro Cashea actualizado.',
              'registro_id': 14801,
              'ficha': {'id': 14801, 'existe': true, 'cashea_inicial_usd': 507.37, 'cashea_usd': 404.63},
            });
          }
          return respuestaJson({'ok': false}, 404);
        }),
      );

      Map<String, dynamic>? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                resultado = await abrirEditarCasheaCobranza(c, api: api, registroId: 14801);
              },
              child: const Text('Editar Cobranza'),
            ),
          ),
        ),
      ));

      await _tocar(tester, find.text('Editar Cobranza'));
      expect(find.text('Editar cobro Cashea #14801'), findsOneWidget);

      await _tocar(tester, find.byKey(const ValueKey('cz_cob_ini_modo_otro')));
      await _tocar(tester, find.byKey(const ValueKey('cz_cob_ini_tipo_bs')));
      await _teclear(tester, find.byKey(const ValueKey('cz_cob_ini_valor')), '283751,12');
      await tester.scrollUntilVisible(find.text('Historial previo (1)'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Historial previo (1)'), findsOneWidget);
      await _teclear(tester, find.byKey(const ValueKey('cz_cob_motivo')), 'Ajuste exacto al pago móvil en Bs');
      await _tocar(tester, find.byKey(const ValueKey('cz_cob_guardar')));

      final post = enviados.singleWhere((r) => r.method == 'POST');
      final campos = Uri.splitQueryString(post.body);
      expect(campos['inicial_bs'], '283751.12');
      expect(campos['monto_bs'], '283751.12');
      expect(campos['motivo'], 'Ajuste exacto al pago móvil en Bs');
      expect(resultado?['cashea_inicial_usd'], 507.37);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
