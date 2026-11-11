import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/ui/filtro_de_lista.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// El botón «Promociones» del POS en la app (0.9.36), el de la web (8019be82): enciende y apaga, va con `promociones=1`
/// al catálogo (`App\Ventas\PromocionesDelPos`, en producción desde el 9 nov 2026), quita los otros filtros al encenderse,
/// enseña la lista en el orden del servidor (a la venta, «Sin precio», agotadas) y cuenta las que se pueden vender.

const _key = ValueKey('pos_boton_promociones');

/// Las promociones como las ordena el servidor: la que se vende, la de precio en 0, la marcada «¿Es promoción?» que este
/// usuario no puede cobrar (sin PD/PM) y la agotada.
const _promociones = [
  {'variation_id': 901, 'nombre': 'Promo batería + gorra', 'sku': 'P-1', 'tipo': 'combo', 'combo': true, 'precio_combo': 45, 'combo_alcanza': 3, 'agotado': false},
  {
    'variation_id': 902,
    'nombre': 'Aceite en promoción',
    'sku': 'P-2',
    'tipo': 'single',
    'precios': [
      {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 9.5},
    ],
  },
  {'variation_id': 903, 'nombre': 'Promo sin precio', 'sku': 'P-3', 'tipo': 'combo', 'combo': true, 'precio_combo': 0, 'combo_alcanza': 2, 'agotado': false},
  {'variation_id': 904, 'nombre': 'Filtro marcado promoción', 'sku': 'P-4', 'tipo': 'single', 'precios': []},
  {'variation_id': 905, 'nombre': 'Promo agotada', 'sku': 'P-5', 'tipo': 'combo', 'combo': true, 'precio_combo': 60, 'combo_alcanza': 0, 'agotado': true},
];

const _filtros = {
  'categorias': [
    {'id': 7, 'nombre': 'Aceites', 'detalle': ''},
  ],
  'marcas': [
    {'id': 12, 'nombre': 'Voltex', 'detalle': ''},
  ],
  'referencias': [
    {'id': 9, 'nombre': 'ML-13', 'detalle': 'Filtros'},
  ],
};

/// El servidor del POS: `pos/inicio` de [tipo] (con [promociones] si se da) y el catálogo, que con `promociones=1` trae
/// [_promociones] en la página 1 y sin `hay_mas`.
Api _api(List<Uri> pedidas, {String tipo = 'pedido', bool? promociones, List<Map<String, dynamic>> lista = _promociones}) => Api(
      cliente: MockClient((r) async {
        pedidas.add(r.url);
        final p = r.url.path;
        if (p.endsWith('/pos/inicio')) {
          final material = tipo == 'pop' || tipo == 'comodato';
          return respuestaJson({
            'success': true,
            'tipo': tipo,
            'nombre': tipo == 'venta' ? 'Vender' : 'Nuevo pedido',
            'ubicaciones': [
              {'id': 3, 'nombre': 'GHM Maturín'},
            ],
            'ubicacion': 3,
            'cambia_ubicacion': false,
            'filtros': material ? null : _filtros,
            if (promociones != null) 'promociones': promociones,
            if (tipo == 'venta') 'caja': {'abierta': true, 'ubicacion': 3},
            if (tipo == 'venta') 'cliente_generico': {'id': 1, 'text': 'Cliente genérico'},
          });
        }
        if (p.endsWith('/pos/productos')) {
          final promos = r.url.queryParameters['promociones'] == '1';
          return respuestaJson({
            'success': true,
            'pagina': 1,
            'hay_mas': !promos,
            'productos': promos
                ? lista
                : [
                    {'variation_id': 700, 'nombre': 'Aceite 20W50', 'sku': 'A-1', 'tipo': 'single', 'precios': [{'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 2.35}]},
                  ],
          });
        }
        return respuestaJson({'success': true});
      }),
    );

void main() {
  group('El estado', () {
    test('encenderlo pide promociones=1 y quita categoría, marca y referencia; encima se vuelven a poner; apagarlo lo quita', () async {
      final pedidas = <Uri>[];
      final e = PosEstado(api: _api(pedidas), tipo: 'pedido', espera: Duration.zero)
        ..ubicacion = 3
        ..inicio = {'filtros': _filtros};
      Map<String, String> ultima() => pedidas.last.queryParameters;

      e.ponerFiltro(categoria: '7');
      e.ponerFiltro(marca: '12');
      await pumpEventQueue();
      expect(ultima()['category_id'], '7');

      e.cambiarPromociones(true);
      await pumpEventQueue();
      expect(ultima()['promociones'], '1');
      expect(ultima().containsKey('category_id'), isFalse, reason: 'para que traiga TODAS las promociones');
      expect(ultima().containsKey('brand_id'), isFalse);
      expect([e.filtroCategoria, e.filtroMarca, e.filtroReferencia], ['', '', '']);
      expect(e.resultados.map((p) => p.variationId), [901, 902, 903, 904, 905], reason: 'en el orden del servidor');
      expect(e.hayMas, isFalse, reason: 'van todas en la página 1');

      e.ponerFiltro(marca: '12');
      await pumpEventQueue();
      expect(ultima()['promociones'], '1');
      expect(ultima()['brand_id'], '12', reason: 'un filtro se puede poner encima');

      e.cambiarPromociones(false);
      await pumpEventQueue();
      expect(ultima().containsKey('promociones'), isFalse);
      expect(ultima()['brand_id'], '12', reason: 'lo puesto encima se queda');
      e.dispose();
    });

    test('la cuenta: las que se pueden vender, sin agotadas ni «Sin precio»', () async {
      final pedidas = <Uri>[];
      final lista = <Map<String, dynamic>>[..._promociones];
      final e = PosEstado(api: _api(pedidas, lista: lista), tipo: 'pedido', espera: Duration.zero)
        ..ubicacion = 3
        ..inicio = {'filtros': _filtros};
      expect(e.cuentaPromociones, (largo: '', corto: ''), reason: 'apagado no dice nada');

      e.cambiarPromociones(true);
      expect(e.cuentaPromociones, (largo: 'Buscando…', corto: 'Buscando…'));
      await pumpEventQueue();
      expect(e.cuentaPromociones, (largo: '2 disponibles', corto: 'Hay 2'));
      expect(e.resultados.where((p) => p.vendible).map((p) => p.variationId), [901, 902]);

      lista
        ..clear()
        ..add(_promociones.first);
      e.buscar('');
      await pumpEventQueue();
      expect(e.cuentaPromociones, (largo: '1 disponible', corto: 'Hay 1'));

      lista
        ..clear()
        ..addAll([_promociones[2], _promociones[4]]);
      e.buscar('');
      await pumpEventQueue();
      expect(e.cuentaPromociones, (largo: 'Ninguna a la venta', corto: 'Ninguna'));

      lista.clear();
      e.buscar('');
      await pumpEventQueue();
      expect(e.cuentaPromociones, (largo: 'Ninguna', corto: 'Ninguna'));
      e.dispose();
    });

    test('se ofrece en el pedido, la cotización y la venta; no en POP ni en comodato, ni si el servidor dice que no hay', () {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': true})));
      bool ofrece(String tipo, Map<String, dynamic> inicio) {
        final e = PosEstado(api: api, tipo: tipo)..inicio = inicio;
        final si = e.ofrecePromociones;
        e.dispose();
        return si;
      }

      expect(ofrece('pedido', {}), isTrue, reason: 'sin la clave, sale: el catálogo de producción ya entiende promociones=1');
      expect(ofrece('cotizacion', {'promociones': true}), isTrue);
      expect(ofrece('venta', {}), isTrue);
      expect(ofrece('pedido', {'promociones': false}), isFalse, reason: 'el negocio no tiene ninguna');
      expect(ofrece('pop', {}), isFalse);
      expect(ofrece('comodato', {}), isFalse);
      final factura = PosEstado(api: api, tipo: 'venta', pedidoId: 50)..inicio = {};
      expect(factura.ofrecePromociones, isFalse, reason: 'facturar un pedido no pasa por el catálogo');
      factura.dispose();
    });
  });

  group('La pantalla', () {
    Future<void> abrir(WidgetTester tester, Api api, String tipo, {Size tamano = const Size(1170, 2532)}) async {
      tester.view.physicalSize = tamano;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: tipo, espera: Duration.zero)));
      await tester.pumpAndSettle();
    }

    testWidgets('en el pedido: entre Categoría y Marca, de dos en dos en el teléfono, con el orden y la cuenta del servidor', (tester) async {
      final semantica = tester.ensureSemantics();
      final pedidas = <Uri>[];
      await abrir(tester, _api(pedidas), 'pedido');
      final boton = find.byKey(_key);
      expect(boton, findsOneWidget);
      expect(find.byType(BotonDeFiltro), findsNWidgets(3));
      // 390 dp no dan para cuatro: Categoría | Promociones arriba, Marca | Referencia abajo, como la web angosta.
      final categoria = tester.getTopLeft(find.widgetWithText(BotonDeFiltro, 'Categoría'));
      final promos = tester.getTopLeft(boton);
      final marca = tester.getTopLeft(find.widgetWithText(BotonDeFiltro, 'Marca'));
      expect(promos.dy, categoria.dy);
      expect(promos.dx, greaterThan(categoria.dx));
      expect(marca.dy, greaterThan(promos.dy));
      expect(tester.getSize(boton).height, greaterThanOrEqualTo(48), reason: 'un toque cómodo');

      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['promociones'], '1');
      // Dice «2 disponibles» o, si no cabe, «Hay 2» (con la letra de las pruebas, cuadrada, no cabe); la voz lee lo largo.
      expect(find.bySemanticsLabel(RegExp('^Promociones: 2 disponibles')), findsOneWidget);
      expect(find.descendant(of: boton, matching: find.byWidgetPredicate((w) => w is Text && (w.data == '2 disponibles' || w.data == 'Hay 2'))), findsOneWidget);
      // El orden es el del servidor: a la venta, luego «Sin precio» y al final la agotada.
      final y = [for (final n in ['Promo batería + gorra', 'Promo sin precio', 'Promo agotada']) tester.getTopLeft(find.text(n)).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue);
      expect(find.text('Agotada'), findsOneWidget);
      expect(find.text('Ver más'), findsNothing, reason: 'todas en la página 1');

      await tester.tap(find.descendant(of: boton, matching: find.byIcon(Icons.close_rounded)));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters.containsKey('promociones'), isFalse);
      expect(find.text('Aceite 20W50'), findsOneWidget);
      expect(find.descendant(of: boton, matching: find.text('Promociones')), findsOneWidget);
      semantica.dispose();
    });

    testWidgets('en Vender (el POS normal) también, y tocarlo otra vez lo apaga', (tester) async {
      final pedidas = <Uri>[];
      await abrir(tester, _api(pedidas, tipo: 'venta'), 'venta');
      await tester.tap(find.byKey(_key));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['promociones'], '1');
      expect(pedidas.last.queryParameters.containsKey('is_sales_order'), isFalse, reason: 'la venta pide lo que se puede vender');
      expect(find.text('Promo batería + gorra'), findsOneWidget);
      await tester.tap(find.byKey(_key));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters.containsKey('promociones'), isFalse);
    });

    testWidgets('en una pantalla ancha va en una sola fila con los otros tres, y la cuenta larga cabe', (tester) async {
      await abrir(tester, _api([]), 'pedido', tamano: const Size(3600, 2400));
      final promos = tester.getTopLeft(find.byKey(_key));
      expect(tester.getTopLeft(find.widgetWithText(BotonDeFiltro, 'Marca')).dy, promos.dy);
      expect(tester.getTopLeft(find.widgetWithText(BotonDeFiltro, 'Referencia')).dy, promos.dy);
      await tester.tap(find.byKey(_key));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(_key), matching: find.text('2 disponibles')), findsOneWidget);
    });

    testWidgets('sin promociones en la tienda lo dice la lista, y el botón dice «Ninguna»', (tester) async {
      await abrir(tester, _api([], lista: const []), 'pedido');
      await tester.tap(find.byKey(_key));
      await tester.pumpAndSettle();
      expect(find.text('Esta tienda no tiene promociones.'), findsOneWidget);
      expect(find.descendant(of: find.byKey(_key), matching: find.text('Ninguna')), findsOneWidget);
    });

    testWidgets('no sale en la solicitud de POP ni si el servidor dice que no hay ninguna', (tester) async {
      await abrir(tester, _api([], tipo: 'pop'), 'pop');
      expect(find.byKey(_key), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await abrir(tester, _api([], promociones: false), 'pedido');
      expect(find.byKey(_key), findsNothing);
      expect(find.byType(BotonDeFiltro), findsNWidgets(3), reason: 'los otros tres siguen');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
