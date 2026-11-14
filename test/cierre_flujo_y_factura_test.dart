import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_cierre_flujo.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/texto_con_formato.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// 14 nov 2026: la ficha «Cierre del flujo de caja» (`AvisoCierreFlujo`; la primera salió ese día) y la factura en los avisos
// de pedidos («con la factura `X`», 13 nov 2026).

Map<String, dynamic> movimiento(int i, {bool entra = false}) => {
      'hora': '16:${(10 + i).toString().padLeft(2, '0')}',
      'tipo': entra ? 'Ingreso' : 'Egreso',
      'entra': entra,
      'descripcion': 'Movimiento $i',
      'categoria': '',
      'canal': 'BDV',
      'monto': 'Bs ${i}0,00',
      'usuario': 'Deimar Meneses',
      'posterior': false,
    };

/// La de producción del 14 nov 2026 (cierre #1, de María Figueroa), con menos canales.
FichaAccion cierre({bool revertido = false, List<Map<String, dynamic>> posteriores = const [], int movimientos = 14}) => FichaAccion.fromJson({
      'clave': 'cierre_flujo',
      'entidad_tipo': 'cierre_flujo',
      'entidad_id': 1,
      'snapshot': {
        'formato': 'cierre_flujo',
        'evento': revertido ? 'revertido' : 'cerrado',
        'titulo': revertido ? 'Cierre del flujo de caja revertido' : 'Cierre del flujo de caja',
        'emoji': revertido ? '⏪' : '🔒',
        'color_cab': revertido ? '#b45309' : '#0f766e',
        'id': 1,
        'fecha': '13/11/2026',
        'tasa': '911,62',
        'canales': [
          {'nombre': 'Bs efectivo', 'moneda': 'bs', 'inicial': 'Bs 542.688,39', 'ingresos': 'Bs 0,00', 'egresos': 'Bs 356.770,00', 'final': 'Bs 185.918,39', 'negativo': false, 'n': 2},
          {'nombre': 'Banesco Panamá', 'moneda': 'usd', 'inicial': r'$ -100,00', 'ingresos': r'$ 0,00', 'egresos': r'$ 0,00', 'final': r'$ -100,00', 'negativo': true, 'n': 0},
          {'nombre': 'BDV', 'moneda': 'bs', 'inicial': 'Bs 378.319,38', 'ingresos': 'Bs 1.500.000,00', 'egresos': 'Bs 1.199.768,18', 'final': 'Bs 678.551,20', 'negativo': false, 'n': 12},
        ],
        'totales': {'ingresos_bs': 'Bs 1.500.000,00', 'egresos_bs': 'Bs 1.556.538,18', 'ingresos_usd': r'$ 1.645,42', 'egresos_usd': r'$ 1.707,45'},
        'n': movimientos,
        'movimientos': [for (var i = 1; i <= movimientos; i++) movimiento(i, entra: i == 3)],
        'posteriores': posteriores,
        'observacion': '',
        'motivo': revertido ? 'Faltó un depósito del BDV' : '',
        'revertido': revertido,
        'soporte': '/gastos/cierre-dia/1/pdf',
        'quien': 'Maria Figueroa',
        'cuando': '14/11/2026 5:49 am',
        'link': '/gastos?filtro=personalizado&desde=2026-11-13&hasta=2026-11-13',
      },
    });

Future<void> pintar(WidgetTester t, FichaAccion f) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        // La burbuja de un grupo deja unos 300 de ancho.
        child: Center(child: SizedBox(width: 300, child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: Api())))),
      ),
    ),
  ));
}

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  test('cierre_flujo es su propia ficha, con su hilo de comentarios', () {
    final f = cierre();
    expect(tipoDeFicha(f), TipoFicha.cierreFlujo);
    final c = comentariosDe(f)!;
    expect((c.tipo, c.id, c.titulo), ('cierre_flujo', 1, 'Cierre del flujo de caja 13/11/2026'), reason: 'el `data-coment-titulo` de la web');
  });

  testWidgets('la ficha del cierre: el día, la tasa, los totales, los canales y los movimientos de 5 en 5', (t) async {
    await pintar(t, cierre());
    expect(t.takeException(), isNull);
    expect(find.text('🔒 CIERRE DEL FLUJO DE CAJA'), findsOneWidget);
    expect(find.text('Flujo de caja del día 13/11/2026'), findsOneWidget);
    expect(find.text(r'Cierre #1 · Tasa 911,62 Bs/$ · 14 movimientos'), findsOneWidget);
    // La tabla: la moneda la dice la fila.
    expect(find.text('1.500.000,00'), findsOneWidget);
    expect(find.text('1.707,45'), findsOneWidget);
    expect(t.widget<Text>(find.text('1.556.538,18')).style?.color, const Color(0xFFB91C1C), reason: 'lo que salió, en rojo');
    // Un canal en negativo, en rojo; uno que se movió dice cuánto.
    expect(t.widget<Text>(find.text(r'$ -100,00')).style?.color, const Color(0xFFB91C1C));
    expect(find.text('12 mov. · +1.500.000,00 · −1.199.768,18'), findsOneWidget);
    // De los 14 movimientos se ven 5, y el resto al tocar.
    expect(find.text('Movimiento 5'), findsOneWidget);
    expect(find.text('Movimiento 6'), findsNothing);
    expect(find.textContaining('+ Bs 30,00'), findsOneWidget, reason: 'el que entró, con «+»');
    await t.ensureVisible(find.byKey(const ValueKey('cierre_flujo_ver_mas')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('cierre_flujo_ver_mas')));
    await t.pumpAndSettle();
    expect(find.text('Movimiento 14'), findsOneWidget);
    expect(find.text('Ver menos'), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_flujo_soporte')), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_flujo_ver_flujo')), findsOneWidget);
    expect(find.text('Maria Figueroa'), findsNothing, reason: 'va dentro del pie, con el cuándo');
    expect(find.textContaining('5:49 am'), findsOneWidget);
  });

  testWidgets('revertido: el sello, el motivo y los movimientos que entraron después', (t) async {
    await pintar(t, cierre(revertido: true, movimientos: 2, posteriores: [movimiento(9, entra: true)..['posterior'] = true]));
    expect(t.takeException(), isNull);
    expect(find.text('⏪ CIERRE DEL FLUJO DE CAJA REVERTIDO'), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_flujo_revertido')), findsOneWidget);
    expect(find.textContaining('Faltó un depósito del BDV'), findsOneWidget);
    expect(find.text('MOVIMIENTOS POSTERIORES AL CIERRE (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_flujo_ver_mas')), findsNothing, reason: 'con 2 movimientos no hay nada que desplegar');
  });

  testWidgets('con un movimiento de más dice «Ver 1 más», y la hora no se parte con la letra grande', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pintar(t, cierre(movimientos: 6));
    expect(t.takeException(), isNull);
    expect(find.text('Ver 1 más'), findsOneWidget);
    final hora = t.renderObject<RenderParagraph>(find.text('16:11'));
    expect(hora.size.height, lessThan(11.5 * 1.3 * 1.6), reason: 'en una línea: a 42 fijos salía «16:1» y debajo «1»');
  });

  test('la cita de una ficha dice su título, no su JSON', () {
    expect(citaDeFicha('{"formato":"cierre_flujo","id":1}'), '📋 Cierre del flujo de caja');
    expect(citaDeFicha('{"titulo":"Pedido 2026/0271","formato":"pedido"}'), '📋 Pedido 2026/0271');
    expect(citaDeFicha('{"formato":"cierre_flujo","id":1'), '📋 Ficha', reason: 'un JSON cortado');
    expect(FichaAccion.fromJson({'clave': 'cierre_flujo', 'entidad_tipo': 'cierre_flujo', 'entidad_id': 1, 'snapshot': {}}).titulo, 'Cierre del flujo de caja');
  });

  testWidgets('cabe en una burbuja estrecha de noche y con la letra grande', (t) async {
    Apariencia.instancia.ponerModo('nocturno');
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pintar(t, cierre());
    expect(t.takeException(), isNull);
    expect(movimientosALaVista, 5);
  });

  group('la factura en los avisos de pedidos', () {
    (List<String>, List<TextSpan>) pintarTexto(String texto) {
      final tocados = <String>[];
      final reconocedores = <GestureRecognizer>[];
      final s = textoConFormato(texto, const TextStyle(), alTocarPedido: tocados.add, reconocedores: reconocedores);
      addTearDown(() {
        for (final r in reconocedores) {
          r.dispose();
        }
      });
      return (tocados, s.children!.cast<TextSpan>());
    }

    test('«con la factura `X`» lleva a la ficha del MISMO pedido del aviso', () {
      final (tocados, partes) = pintarTexto('🧾 **Ana** facturó el pedido `qLNXO` de JUAN con la factura `127089`.');
      final factura = partes.singleWhere((p) => p.text == '127089');
      expect(factura.recognizer, isA<TapGestureRecognizer>());
      (factura.recognizer! as TapGestureRecognizer).onTap!();
      expect(tocados, ['qLNXO']);
      expect(factura.style?.decoration, TextDecoration.underline);
      expect(partes.map((p) => p.text).join(), '🧾 Ana facturó el pedido qLNXO de JUAN con la factura 127089.');
    });

    test('«(factura `X`)» de las etapas siguientes, también', () {
      final (tocados, partes) = pintarTexto('🚚 **Luis** despachó el pedido `2026/0559` de PEDRO (factura `127100`).');
      (partes.singleWhere((p) => p.text == '127100').recognizer! as TapGestureRecognizer).onTap!();
      expect(tocados, ['2026/0559']);
    });

    test('una factura sin pedido en el texto no se toca', () {
      final (_, partes) = pintarTexto('La factura `127089` ya está impresa.');
      expect(partes.singleWhere((p) => p.text == '127089').recognizer, isNull);
    });
  });
}
