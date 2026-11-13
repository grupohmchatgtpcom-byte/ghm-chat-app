import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// El POS de mentira (como el de `fase6_pos_test.dart`): el inicio, el catálogo, un cliente, el carrito que calcula lo
/// que se le pide (el descuento, recortado a 40) y guardar. Con [sinRed], todo falla como sin señal.
class _Servidor {
  _Servidor([this.tipo = 'pedido']);

  final String tipo;
  bool sinRed = false;
  final carritos = <Map<String, dynamic>>[];
  final guardados = <Map<String, dynamic>>[];
  late final api = Api(cliente: MockClient(_responder));

  bool get _material => tipo == 'pop' || tipo == 'comodato';

  Future<http.Response> _responder(http.Request r) async {
    if (sinRed) throw const SocketException('Sin red');
    final p = r.url.path;
    if (p.endsWith('/pos/inicio')) {
      return respuestaJson({
        'success': true,
        'tipo': tipo,
        'nombre': switch (tipo) { 'pop' => 'Solicitud de POP', 'venta' => 'Vender', _ => 'Nuevo pedido' },
        'ubicaciones': [
          {'id': 19, 'nombre': 'GHMOIL'},
          {'id': 20, 'nombre': 'GHM Maturín'},
        ],
        'ubicacion': 19,
        'cambia_ubicacion': true,
        if (_material) 'parametro': 'pedido_pop',
        'negociacion': {'visible': !_material && tipo != 'venta', 'condicion': 'contado', 'moneda': 'divisa'},
        'puede_descuento': !_material && tipo != 'venta',
        'puede_dias': false,
        if (tipo == 'venta') 'caja': {'abierta': true, 'ubicacion': 19},
        if (tipo == 'venta') 'cliente_generico': {'id': 1, 'text': 'Cliente genérico'},
      });
    }
    if (p.endsWith('/pos/productos')) {
      return respuestaJson({
        'success': true,
        'productos': [
          if (_material)
            {'variation_id': 501, 'nombre': 'Afiche GHM', 'sku': 'POP-1', 'tipo': 'single', 'precios': [], 'costo': 12.5}
          else
            {
              'variation_id': 700,
              'nombre': 'Aceite 20W50',
              'sku': 'A-1',
              'tipo': 'single',
              'precios': [
                {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 2},
                {'tipo': 'pm1', 'nombre': 'MAYOR', 'monto': 10},
              ],
            },
        ],
      });
    }
    if (p.endsWith('/pos/clientes')) {
      return respuestaJson([
        {'id': 77, 'text': 'ZZ Bodega (GHM-1)', 'mobile': '04141234567', 'pay_term_number': 30},
      ]);
    }
    if (p.endsWith('/pos/carrito')) {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      carritos.add(b);
      final lineas = [
        for (final l in (b['lineas'] as List).cast<Map<String, dynamic>>())
          {
            'variation_id': l['variation_id'],
            'cantidad': l['cantidad'],
            'precio': l['tipo_precio'] == 'pm1' ? 10 : 2,
            'precio_lista': l['tipo_precio'] == 'pm1' ? 10 : 2,
            'total': (l['tipo_precio'] == 'pm1' ? 10 : 2) * (l['cantidad'] as num),
            'opciones': [],
            'empaques': [],
          },
      ];
      final subtotal = lineas.fold<num>(0, (a, l) => a + (l['total'] as num));
      final pedido = ((b['descuento_pct'] ?? 0) as num).toDouble();
      final pct = pedido > 40 ? 40.0 : pedido;
      return respuestaJson({
        'success': true,
        'lineas': lineas,
        'errores': [],
        'descuento': {'puede': true, 'pedido': pedido, 'pct': pct, 'tope': 40, 'monto': subtotal * pct / 100},
        // El modo que se pidió, sin forzar otro: así no se olvida lo escrito en las líneas.
        'descuentos': {'visible': false, 'modo': b['descuento_modo'] ?? 'ninguno'},
        'subtotal': subtotal,
        'total': subtotal * (1 - pct / 100),
      });
    }
    guardados.add(jsonDecode(r.body) as Map<String, dynamic>);
    return respuestaJson({'success': true, 'msg': _material ? 'Solicitud registrada.' : 'Pedido registrado correctamente.'});
  }
}

/// La sesión de la app: el usuario 3, con su almacén.
AppEstado _sesion(Api api, AlmacenLocal local) => AppEstado(api: api, almacen: AlmacenFalso(), local: local)
  ..arranque = Arranque.fromJson({
    'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
    'permisos': {},
    'herramientas_propias': [],
  });

/// La app con su sesión y un botón que abre la pantalla, como el ⊞ del chat; [alVolver] recibe lo que devolvió.
Future<void> _montar(WidgetTester tester, AppEstado sesion, Widget Function() pantalla, {void Function(String?)? alVolver}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: sesion,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final r = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => pantalla()));
                alVolver?.call(r);
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  ));
}

Future<void> _abrir(WidgetTester tester) async {
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

/// Lo guardado con esa clave, o null si no hay nada (o se borró).
Map<String, dynamic>? _guardado(AlmacenEnMemoria local, String clave) {
  final t = local.datos[clave];
  return t == null || t.isEmpty ? null : jsonDecode(t) as Map<String, dynamic>;
}

const _clavePedido = 'u3_borrador_pedido_c40';

/// Un pedido a medias tal como lo deja [PosEstado.paraBorrador]: 3 de aceite para la Bodega, a crédito, con el inicio.
Map<String, dynamic> _pedidoAMedias() {
  final e = PosEstado(api: Api(), tipo: 'pedido', conv: 40)
    ..inicio = {
      'success': true,
      'nombre': 'Nuevo pedido',
      'ubicaciones': [
        {'id': 19, 'nombre': 'GHMOIL'},
      ],
      'ubicacion': 19,
      'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa'},
      'puede_descuento': true,
    }
    ..ubicacion = 19
    ..cliente = {'id': 77, 'text': 'ZZ Bodega (GHM-1)'}
    ..condicion = 'credito';
  e.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite 20W50', 'sku': 'A-1'}), 3));
  final b = e.paraBorrador();
  e.dispose();
  return b;
}

/// El campo del descuento de la factura y el de la nota, en «Revisar».
final _campoDescuento = find.byWidgetPredicate((w) => w is TextField && w.decoration?.suffixText == '%');
final _campoNota = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Entrega, condiciones…');

/// El borrador del POS de la app (29 oct 2026): el pedido, la cotización y las solicitudes de POP y de comodato se
/// guardan en el teléfono y, al volver a abrir, se ofrece seguir con ellos. La venta no.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('borradores_pos_');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    Borrador.carpetaDePrueba = null;
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Un borrado de fondo de la pantalla aún en curso: es la carpeta temporal del sistema.
    }
  });

  test('cada tipo y cada grupo, su borrador; la venta y facturar un pedido no llevan, ni sin sesión', () {
    final local = AlmacenEnMemoria();
    expect(PosEstado(api: Api(), tipo: 'pedido', conv: 40, local: local, miId: 3).borrador?.clave, 'u3_borrador_pedido_c40');
    expect(PosEstado(api: Api(), tipo: 'cotizacion', local: local, miId: 3).borrador?.clave, 'u3_borrador_cotizacion_c0');
    expect(PosEstado(api: Api(), tipo: 'comodato', conv: 9, local: local, miId: 3).borrador?.clave, 'u3_borrador_comodato_c9');
    expect(PosEstado(api: Api(), tipo: 'venta', local: local, miId: 3).borrador, isNull);
    expect(PosEstado(api: Api(), tipo: 'venta', pedidoId: 42, conv: 7, local: local, miId: 3).borrador, isNull, reason: 'facturar un pedido');
    expect(PosEstado(api: Api(), tipo: 'pedido', miId: 3).borrador, isNull, reason: 'sin almacén');
    expect(PosEstado(api: Api(), tipo: 'pedido', local: local).borrador, isNull, reason: 'sin saber quién es');
  });

  test('el pedido se guarda entero y sin el carrito, y al seguirlo se pide el carrito con lo mismo', () async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    final e = PosEstado(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero, local: local, miId: 3);
    expect(await e.leerBorrador(), isNull, reason: 'nada a medias');
    await e.cargar();
    e.elegirCliente({'id': 77, 'text': 'ZZ Bodega (GHM-1)', 'pay_term_number': 30});
    e.agregar(e.resultados.single);
    final l = e.lineas.single..nota = 'La de 4 litros';
    e.cambiarCantidad(l, 3);
    e.elegirPrecio(l, 'pm1');
    e.cambiarNegociacion(condicion: 'credito', moneda: 'bcv');
    e.cambiarDias(15);
    e.cambiarDescuento(5);
    e.cambiarModoDescuento('producto');
    e.cambiarDto(l, 7.5);
    e.cambiarDto2(l, 2);
    e.cambiarDesc1(3);
    e.cambiarDesc2(1.5);
    e.cambiarAutomatico(true);
    e.cambiarNota('Entregar el lunes');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    // Con el equipo ocupado (toda la suite a la vez) el temporizador del guardado puede atrasarse: se espera, con tope.
    for (var i = 0; i < 100 && _guardado(local, _clavePedido) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final g = _guardado(local, _clavePedido);
    expect(g, isNotNull, reason: 'se guardó solo, medio segundo después del último cambio');
    expect(g!.containsKey('carrito'), isFalse, reason: 'lo que calcula el servidor no se guarda');
    expect(jsonEncode(g['lineas']).contains('calculada'), isFalse);
    e.dispose();

    // Al volver a abrir.
    final s2 = _Servidor();
    final e2 = PosEstado(api: s2.api, tipo: 'pedido', conv: 40, espera: Duration.zero, local: local, miId: 3);
    final b = await e2.leerBorrador();
    expect(b, isNotNull);
    e2.seguirBorrador(b!);
    expect(e2.inicioDelBorrador, isTrue, reason: 'el inicio guardado pinta la pantalla mientras llega el del servidor');
    expect(e2.nombre, 'Nuevo pedido');
    expect(e2.ubicacion, 19);
    expect(e2.cliente?['text'], 'ZZ Bodega (GHM-1)');
    final l2 = e2.lineas.single;
    expect(l2.producto.nombre, 'Aceite 20W50');
    expect(l2.producto.precios, hasLength(2), reason: 'la línea se pinta sin volver a buscar el producto');
    expect(l2.cantidad, 3);
    expect(l2.tipoPrecio, 'pm1');
    expect(l2.editada, isTrue);
    expect(l2.nota, 'La de 4 litros');
    expect(l2.dtoPct, 7.5);
    expect(l2.dto2Pct, 2);
    expect(l2.calculada, isNull, reason: 'el precio lo vuelve a poner el servidor');
    expect(e2.condicion, 'credito');
    expect(e2.moneda, 'bcv');
    expect(e2.dias, 15);
    expect(e2.descuentoPct, 5);
    expect(e2.modoDescuento, 'producto');
    expect(e2.automatico, isTrue);
    expect(e2.desc1Pct, 3);
    expect(e2.desc2Pct, 1.5);
    expect(e2.nota, 'Entregar el lunes');

    await e2.cargar();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(e2.inicioDelBorrador, isFalse, reason: 'ya llegó el del servidor');
    expect(e2.condicion, 'credito', reason: 'la negociación es la elegida, no la de por defecto');
    final c = s2.carritos.single;
    expect(c['contact_id'], 77);
    expect(c['location_id'], 19);
    expect(c['condicion'], 'credito');
    expect(c['moneda'], 'bcv');
    expect(c['dias'], 15);
    expect(c['descuento_pct'], 5);
    expect(c['descuento_modo'], 'producto');
    expect(c['automatico'], isTrue);
    expect(c['desc1_pct'], 3);
    expect(c['desc2_pct'], 1.5);
    expect(c.containsKey('cliente_nuevo'), isFalse, reason: 'el servidor ya lo había visto elegido');
    expect(c['lineas'], [
      {'variation_id': 700, 'cantidad': 3, 'tipo_precio': 'pm1', 'editada': true, 'nota': 'La de 4 litros', 'dto_pct': 7.5, 'dto2_pct': 2},
    ]);
    expect(e2.lineas.single.calculada?['precio'], 10, reason: 'el precio, del servidor');
    e2.dispose();
  });

  test('el cliente elegido sin señal se le avisa al servidor al seguir (el cliente especial cambia el modo)', () async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    final e = PosEstado(api: s.api, tipo: 'cotizacion', espera: Duration.zero, local: local, miId: 3);
    await e.leerBorrador();
    await e.cargar();
    s.sinRed = true;
    e.agregar(e.resultados.single);
    e.elegirCliente({'id': 77, 'text': 'ZZ Bodega (GHM-1)'});
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(e.errorCarrito, 'Sin conexión: no se pudo calcular el pedido.');
    expect(_guardado(local, 'u3_borrador_cotizacion_c0')?['cliente_nuevo'], isTrue);
    e.dispose();

    s.sinRed = false;
    final e2 = PosEstado(api: s.api, tipo: 'cotizacion', espera: Duration.zero, local: local, miId: 3);
    e2.seguirBorrador((await e2.leerBorrador())!);
    await e2.cargar();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.carritos.last['cliente_nuevo'], isTrue);
    expect(s.carritos.last['contact_id'], 77);
    e2.dispose();
  });

  test('vaciar el pedido (cambiar de tienda) borra lo guardado: no se ofrece un borrador vacío', () async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    final e = PosEstado(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero, local: local, miId: 3);
    await e.leerBorrador();
    await e.cargar();
    e.agregar(e.resultados.single);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(_guardado(local, _clavePedido), isNotNull);
    await e.cambiarUbicacion(20);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(local.datos[_clavePedido], '');
    e.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(local.datos[_clavePedido], '', reason: 'al cerrar tampoco se guarda: no queda nada');
  });

  test('la tienda del borrador que ya no es de las suyas se vacía, como al cambiar de tienda; otra de las suyas se respeta', () async {
    final s = _Servidor();
    final local = AlmacenEnMemoria();
    final linea = {
      'producto': {'variation_id': 700, 'nombre': 'Aceite 20W50'},
      'cantidad': 2,
    };
    final e = PosEstado(api: s.api, tipo: 'pedido', espera: Duration.zero, local: local, miId: 3)
      ..seguirBorrador({
        'ubicacion': 99,
        'cliente': {'id': 77, 'text': 'ZZ Bodega (GHM-1)'},
        'lineas': [linea],
      });
    await e.cargar();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(e.ubicacion, 19);
    expect(e.lineas, isEmpty);
    expect(e.cliente, isNull);
    expect(e.avisoBorrador, contains('ya no está entre las tuyas'));
    expect(s.carritos, isEmpty, reason: 'nada que calcular');
    e.dispose();

    final e2 = PosEstado(api: s.api, tipo: 'pedido', espera: Duration.zero, local: local, miId: 3)
      ..seguirBorrador({
        'ubicacion': 20,
        'lineas': [linea],
      });
    await e2.cargar();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(e2.ubicacion, 20, reason: 'la que había elegido, que sigue siendo de las suyas');
    expect(e2.lineas, hasLength(1));
    expect(s.carritos.single['location_id'], 20);
    e2.dispose();
  });

  testWidgets('el pedido: rellenar, salir y volver a abrir; «Seguir» lo restaura y enviarlo lo borra', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    String? devuelto;
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero),
        alVolver: (r) => devuelto = r);
    await _abrir(tester);
    expect(find.text('Nuevo pedido'), findsOneWidget);
    expect(find.textContaining('a medias'), findsNothing, reason: 'no había nada');

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crédito'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BCV'));
    await tester.pumpAndSettle();
    await tester.enterText(_campoDescuento, '5');
    await tester.pumpAndSettle();
    await tester.enterText(_campoNota, 'Entregar el lunes');
    await tester.pumpAndSettle();
    expect(s.carritos.last['descuento_pct'], 5);

    // Salir: de «Revisar» al catálogo y fuera. Ya no dice que se pierde.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Lo que elegiste queda guardado en este teléfono: al volver a abrirlo, podrás seguir.'), findsOneWidget);
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    expect(find.text('abrir'), findsOneWidget);
    final g = _guardado(local, _clavePedido)!;
    expect(g['condicion'], 'credito');
    expect(g['nota'], 'Entregar el lunes', reason: 'al cerrar, lo pendiente se guarda sin esperar');

    final antes = s.carritos.length;
    await _abrir(tester);
    expect(find.text('Tienes un pedido a medias'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(find.text('1 producto · 2 uds'), findsOneWidget);
    expect(find.text('ZZ Bodega (GHM-1)'), findsOneWidget);
    expect(s.carritos.length, antes + 1, reason: 'restaurado, el carrito se vuelve a pedir al servidor');
    expect(s.carritos.last['contact_id'], 77);
    expect(s.carritos.last['condicion'], 'credito');
    expect(s.carritos.last['moneda'], 'bcv');
    expect(s.carritos.last['descuento_pct'], 5);
    expect(s.carritos.last['lineas'], [
      {'variation_id': 700, 'cantidad': 2, 'editada': true},
    ]);

    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    expect(tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>).at(0)).selected, {'credito'});
    expect(tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>).at(1)).selected, {'bcv'});
    expect(tester.widget<TextField>(_campoDescuento).controller!.text, '5');
    expect(tester.widget<TextField>(_campoNota).controller!.text, 'Entregar el lunes');

    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();
    expect(devuelto, 'Pedido registrado correctamente.');
    expect(s.guardados.single['condicion'], 'credito');
    expect(s.guardados.single['nota'], 'Entregar el lunes');
    expect(local.datos[_clavePedido], '', reason: 'enviado: el borrador sobra');

    await _abrir(tester);
    expect(find.text('Tienes un pedido a medias'), findsNothing, reason: 'ya no se ofrece');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Empezar otro» lo deja vacío y borra el borrador', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    await Borrador(local, clave: _clavePedido).guardar(_pedidoAMedias());
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero));
    await _abrir(tester);
    expect(find.text('Tienes un pedido a medias'), findsOneWidget);
    expect(find.text('Lo dejaste sin enviar. ¿Lo sigues o empiezas otro?'), findsOneWidget);
    await tester.tap(find.text('Empezar otro'));
    await tester.pumpAndSettle();
    expect(find.text('Elegir el cliente'), findsOneWidget, reason: 'sin el cliente del borrador');
    expect(find.textContaining('producto ·'), findsNothing, reason: 'sin sus productos');
    expect(local.datos[_clavePedido], '', reason: 'y lo guardado, fuera');
    expect(s.carritos, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la Solicitud de POP también: «Tienes una solicitud de POP a medias»', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('pop');
    String? devuelto;
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'pop', conv: 40), alVolver: (r) => devuelto = r);
    await _abrir(tester);
    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    expect(_guardado(local, 'u3_borrador_pop_c40'), isNotNull);

    await _abrir(tester);
    expect(find.text('Tienes una solicitud de POP a medias'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(find.text('1 producto · 1 uds'), findsOneWidget);
    expect(find.text('Costo interno \$12,50'), findsOneWidget);
    expect(find.text('ZZ Bodega (GHM-1)'), findsOneWidget);
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();
    expect(devuelto, 'Solicitud registrada.');
    expect(s.guardados.single['tipo'], 'pop');
    expect(s.guardados.single['contact_id'], 77);
    expect(s.guardados.single['lineas'], [
      {'variation_id': 501, 'cantidad': 1},
    ]);
    expect(s.carritos, isEmpty, reason: 'la solicitud no lleva carrito');
    expect(local.datos['u3_borrador_pop_c40'], '');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el borrador de otro grupo, de otro tipo o de otra persona no sale', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor();
    for (final k in ['u3_borrador_pedido_c41', 'u3_borrador_cotizacion_c40', 'u9_borrador_pedido_c40']) {
      await Borrador(local, clave: k).guardar(_pedidoAMedias());
    }
    final antes = Map<String, String>.of(local.datos);
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero));
    await _abrir(tester);
    expect(find.textContaining('a medias'), findsNothing);
    expect(find.text('Elegir el cliente'), findsOneWidget);
    expect(local.datos, antes, reason: 'los de los demás, intactos');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la venta no ofrece borrador ni guarda uno', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('venta');
    await Borrador(local, clave: 'u3_borrador_venta_c0').guardar(_pedidoAMedias());
    final antes = Map<String, String>.of(local.datos);
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'venta', espera: Duration.zero));
    await _abrir(tester);
    expect(find.textContaining('a medias'), findsNothing);
    expect(find.text('Cliente genérico'), findsOneWidget);
    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Revisar y cobrar'), findsOneWidget);
    expect(local.datos, antes, reason: 'nada se guardó');
    await tester.pumpWidget(const SizedBox());
    expect(local.datos, antes, reason: 'ni al cerrar');
  });

  testWidgets('sin red, «Seguir» pinta el pedido guardado y «Reintentar» lo completa con el servidor', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor()..sinRed = true;
    await Borrador(local, clave: _clavePedido).guardar(_pedidoAMedias());
    await _montar(tester, _sesion(s.api, local), () => PosSolicitudPantalla(api: s.api, tipo: 'pedido', conv: 40, espera: Duration.zero));
    await _abrir(tester);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo pedido'), findsOneWidget, reason: 'con el inicio que se guardó');
    expect(find.text('ZZ Bodega (GHM-1)'), findsOneWidget);
    expect(find.text('1 producto · 3 uds'), findsOneWidget);
    expect(find.text('Sin conexión: no se pudo buscar.'), findsOneWidget);
    expect(s.carritos, isEmpty);

    s.sinRed = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Aceite 20W50'), findsOneWidget, reason: 'el catálogo, del servidor');
    expect(s.carritos.single['condicion'], 'credito');
    expect(s.carritos.single['contact_id'], 77);
    expect(s.carritos.single['lineas'], [
      {'variation_id': 700, 'cantidad': 3},
    ]);
    await tester.pumpWidget(const SizedBox());
  });
}
