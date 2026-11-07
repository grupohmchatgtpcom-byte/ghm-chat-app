import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/galeria_soportes.dart';
import 'package:chat_ghm/ui/texto_con_formato.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo que la web del chat ganó y la app trae desde la 0.8.2 (26 oct 2026).
void main() {
  test('el número de un pedido en un aviso se toca y lleva a su ficha; otro código, no', () {
    final tocados = <String>[];
    final reconocedores = <GestureRecognizer>[];
    final s = textoConFormato(
      '✅ **Ana** autorizó el pedido `2026/0271` de JUAN. Código `ABC`.',
      const TextStyle(),
      alTocarPedido: tocados.add,
      reconocedores: reconocedores,
    );
    final partes = s.children!.cast<TextSpan>();
    final folio = partes.singleWhere((p) => p.text == '2026/0271');
    expect(folio.recognizer, isA<TapGestureRecognizer>());
    (folio.recognizer! as TapGestureRecognizer).onTap!();
    expect(tocados, ['2026/0271']);
    expect(partes.singleWhere((p) => p.text == 'ABC').recognizer, isNull, reason: 'solo lo que va tras «pedido »');
    expect(partes.map((p) => p.text).join(), '✅ Ana autorizó el pedido 2026/0271 de JUAN. Código ABC.');
    for (final r in reconocedores) {
      r.dispose();
    }
  });

  testWidgets('la ficha de un egreso como en la web: soporte, monto ámbar con «−», detalle y el Flujo de Caja', (tester) async {
    final ficha = FichaAccion.fromJson({
      'clave': 'gasto',
      'entidad_tipo': 'gasto',
      'entidad_id': 102417,
      'snapshot': {
        'formato': 'movimiento',
        'id': 102417,
        'tipo': 'Egreso',
        'entra': false,
        'titulo': 'Egreso registrado',
        'emoji': '💸',
        'color_cab': '#b45309',
        'fecha': '24/10/2026',
        'origen': 'Flujo de Caja',
        'descripcion': 'Suministro de Combustible Hilux 58 Lts',
        'monto': r'Bs 26.278,60 ($ 29,65)',
        'categoria': 'VEHICULOS',
        'cuenta': 'BDV · VES',
        'forma_pago': 'Pago móvil',
        'referencia': '7786037918',
        'tasa': '886,23',
        'registro': 'Deimar Meneses',
        'quien': 'Deimar Meneses',
        'cuando': '24/10/2026 5:11 pm',
        'link': '/gastos/flujo-caja',
        'soporte': '/uploads/gastos_comprobantes/2026-10/comp_1.jpg',
        'soportes': ['/uploads/gastos_comprobantes/2026-10/comp_1.jpg'],
      },
    });
    expect(tipoDeFicha(ficha), TipoFicha.movimiento);
    expect(comentariosDe(ficha)?.tipo, 'gasto', reason: 'su hilo es el del gasto, como la web');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: Api())))),
    ));
    expect(find.text('💸 EGRESO REGISTRADO'), findsOneWidget);
    expect(find.text('Suministro de Combustible Hilux 58 Lts'), findsOneWidget);
    expect(find.text('Egreso · 24/10/2026 · #102417 · Flujo de Caja'), findsOneWidget);
    final monto = tester.widget<Text>(find.text(r'− Bs 26.278,60 ($ 29,65)'));
    expect(monto.style?.color, const Color(0xFFB45309), reason: 'lo que sale, en ámbar (`.mvc-monto.sale`)');
    expect(find.text('VEHICULOS'), findsOneWidget);
    expect(find.text('7786037918'), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
    expect(find.text('Abrir Flujo de Caja ↗'), findsOneWidget);
  });

  testWidgets('el catálogo dice la presentación y, con ella, el stock en cajas (`CatalogoChat`, 24 oct)', (tester) async {
    Future<void> pintar(Map<String, dynamic> item) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TarjetaFicha(
                ficha: FichaAccion.fromJson({
                  'clave': 'catalogo',
                  'entidad_tipo': 'catalogo',
                  'entidad_id': 0,
                  'snapshot': {'vista': 'ambos', 'ubicacion': 'GHMOIL', 'usuario_nombre': 'Ana', 'total': 1, 'items': [item]},
                }),
                contexto: ContextoFicha(api: Api()),
              ),
            ),
          ),
        ));

    await pintar({'nombre': 'Aceite 20W50', 'sku': 'AC-20', 'stock': 12, 'presentacion': '1x6', 'mayor': 10, 'detal': 12, 'imagen': ''});
    expect(find.text('Presentación: 1x6'), findsOneWidget);
    expect(find.text('Stock: 12 cajas'), findsOneWidget);

    await pintar({'nombre': 'Filtro', 'sku': 'FI-1', 'stock': 3, 'mayor': 5, 'imagen': ''});
    expect(find.textContaining('Presentación'), findsNothing);
    expect(find.text('Stock: 3'), findsOneWidget, reason: 'sin presentación, unidades, como siempre');

    // 7 nov 2026: `empaque` se enseña en toda ubicación; el stock sigue en unidades donde no se cuenta por caja.
    await pintar({'nombre': 'Aceite 15W40', 'sku': 'AC-15', 'stock': 4, 'empaque': '1x12', 'detal': 9, 'imagen': ''});
    expect(find.text('Presentación: 1x12'), findsOneWidget);
    expect(find.text('Stock: 4'), findsOneWidget);
  });

  testWidgets('un descuento de CxC2 llega por la ficha del cobro y se ve como descuento, no como un pago', (tester) async {
    final s = {
      'id': 55,
      'existe': true,
      'clase': 'descuento',
      'clase_label': 'Descuento',
      'descuento_tipo': 'general',
      'estado': 'verificado',
      'estado_label': 'Verificado',
      'cliente': {'id': 5, 'nombre': 'Inversiones Delta'},
      'metodo_label': 'Pago móvil',
      'banco': 'Banesco',
      'monto_bs': 0,
      'tasa': 0,
      'total_usd': 120,
      'ref': '',
      'fecha_pago': '2026-10-26',
      'facturas': [
        {'numero': 'F-9', 'monto': 120},
      ],
      'reporto': {'id': 8, 'nombre': 'Luis Gómez'},
      'registrado_en': '2026-10-26 12:00:00',
      'verificado': {'por': 'Ana Ruiz', 'fecha': '2026-10-26 12:30:00', 'nota': ''},
      'procesado': null,
      'fotos': 0,
    };
    final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'cobros': {'55': s}, 'puede_cxc2': false})));
    final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': 55, 'snapshot': s});
    expect(ficha.titulo, 'Descuento');
    expect(comentariosDe(ficha)?.titulo, 'Descuento #55 · Inversiones Delta');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3)))),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Descuento #55'), findsOneWidget);
    expect(find.text('Descuento · no es un pago'), findsOneWidget);
    expect(find.text('− \$120,00'), findsOneWidget, reason: 'con el «−»: baja la deuda, no es dinero que entra');
    expect(find.text('Descuento general · pedido el 26/10'), findsOneWidget);
    expect(find.text('Baja la factura al procesarlo: no es un pago.'), findsOneWidget);
    expect(find.textContaining('Pago móvil'), findsNothing, reason: 'un descuento no tiene método ni referencia');
    await tester.pumpWidget(const SizedBox());
  });

  test('un soporte es PDF por su dirección', () {
    expect(esPdf('/uploads/x/comp.PDF'), isTrue);
    expect(esPdf('/uploads/x/comp.pdf?v=2'), isTrue);
    expect(esPdf('/uploads/x/comp.jpg'), isFalse);
  });
}
