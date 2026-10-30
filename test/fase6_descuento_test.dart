import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/descuento_estado.dart';
import 'package:chat_ghm/pantallas/descuento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Solicitar descuento» nativo (27 oct 2026): las cuentas copiadas de la web (`cxc2/descuento_chat.blade.php`), el
// estado contra `descuento/*` (los MISMOS métodos de `DescuentoChatController`, con el token) y la pantalla paso a paso.

/// Las facturas de `descuento/cliente/{id}`, como las da `DescuentoDelChat::facturas`.
List<Map<String, dynamic>> facturasJson() => [
      {'numero': '0001', 'fecha': '01/10/2026', 'total': 240, 'saldo': 240, 'vence': '2026-10-10', 'dias_vencida': 17, 'ya_reportado': 0, 'disponible': 240, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'vencida': true, 'valery': false, 'con_lineas': true, 'desc_pendiente': 0},
      {'numero': 'V-0450', 'fecha': '02/01/2026', 'total': 100, 'saldo': 100, 'vence': '2026-01-02', 'dias_vencida': 298, 'ya_reportado': 0, 'disponible': 100, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'vencida': true, 'valery': true, 'con_lineas': false, 'desc_pendiente': 5},
      {'numero': '0002', 'fecha': '20/10/2026', 'total': 90, 'saldo': 90, 'vence': '2026-11-19', 'dias_vencida': 0, 'ya_reportado': 20, 'disponible': 70, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'vencida': false, 'valery': false, 'con_lineas': true, 'desc_pendiente': 0},
      {'numero': '0003', 'fecha': '21/10/2026', 'total': 50, 'saldo': 50, 'vence': '2026-11-20', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 50, 'desc2': 0, 'reserva_desc2': false, 'ambigua': true, 'vencida': false, 'valery': false, 'con_lineas': true, 'desc_pendiente': 0},
    ];

const clientesJson = [
  {'id': 9, 'nombre': 'Taller El Tornillo', 'empresa': 'Repuestos C.A.', 'rif': 'J-40123456-7', 'telefono': '', 'deuda': 340, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
  {'id': 12, 'nombre': 'Luis Pérez', 'empresa': '', 'rif': '', 'telefono': '0414', 'deuda': 0, 'en_revision': 0, 'vendedor': '', 'reciente': true},
];

/// `api/chat/v1/descuento/*`, como lo contesta `DescuentoChatController`.
MockClient servidorDescuento({List<http.Request>? pedidos}) => MockClient((r) async {
      pedidos?.add(r);
      final p = r.url.path;
      if (r.method == 'POST' && p.endsWith('/descuento')) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        if ('${d['observacion']}'.contains('rechazar')) {
          return respuestaJson({'success': false, 'msg': 'No se pudo registrar el descuento: supera el saldo.'}, 422);
        }
        final monto = d['tipo'] == 'general' ? d['monto'] : 38;
        return respuestaJson({'success': true, 'id': 77, 'monto': monto, 'msg': 'Solicitud de descuento #77 enviada', 'ficha_en': 'el grupo «GHM OIL Ana»', 'avisados': 1});
      }
      if (p.endsWith('/descuento/clientes')) {
        final q = (r.url.queryParameters['q'] ?? '').toLowerCase();
        return respuestaJson({'success': true, 'clientes': q.isEmpty ? clientesJson : clientesJson.where((c) => '${c['nombre']}'.toLowerCase().contains(q)).toList()});
      }
      if (p.endsWith('/factura')) {
        final numero = r.url.queryParameters['numero'];
        final f = facturasJson().where((x) => x['numero'] == numero).firstOrNull;
        if (f == null) return respuestaJson({'success': false, 'msg': 'Esa factura ya no tiene saldo o no es de este cliente.'}, 404);
        final conLineas = f['con_lineas'] == true;
        return respuestaJson({
          'success': true,
          'factura': {...f, 'pagado': 0, 'total_original': f['total'], 'descuento_total': 0, 'negociacion': 'Contado · Divisa', 'sugerido_pct': conLineas ? 5 : null},
          'lineas': conLineas
              ? [
                  {'id': 501, 'producto': 'Aceite 20W50', 'cantidad': 2, 'precio': 50, 'subtotal': 100, 'actual': 45},
                  {'id': 502, 'producto': 'Filtro de aire', 'cantidad': 1, 'precio': 140, 'subtotal': 140, 'actual': 140},
                ]
              : [],
          'contenido': {
            'factura': {
              'numero': numero,
              'cliente': 'Taller El Tornillo (GHM-0033)',
              'creador': 'Ana',
              'fecha': '2026-10-01 10:00:00',
              'total': f['total'],
              'pagado': 0,
              'devuelto': 0,
              'saldo': f['saldo'],
              'subtotal': f['total'],
              'descuento': 0,
              'impuesto': 0,
              'envio': 0,
              'ubicacion': 'GHM OIL',
              'vendedor': 'Ana',
              'credito': '30 días',
              'notas': 'Entregar en la tienda',
              'nota_interna': 'Cliente puntual',
            },
            'lineas': conLineas
                ? [
                    {'codigo': 'AC-1', 'producto': 'Aceite 20W50', 'unidad': 'Unidad', 'cantidad': 2, 'precio': 50, 'precio_neto': 45, 'descuento': 10, 'subtotal': 90},
                  ]
                : [],
            'movimientos': [
              {'fecha': '2026-10-01', 'tipo': 'factura', 'titulo': 'Factura emitida', 'detalle': '', 'monto': f['total'], 'signo': 1},
            ],
          },
        });
      }
      if (RegExp(r'/descuento/cliente/\d+$').hasMatch(p)) {
        return respuestaJson({'success': true, 'facturas': facturasJson()});
      }
      return respuestaJson({'success': false, 'msg': 'Ruta desconocida'}, 404);
    });

FacturaDescuento factura({double total = 240, double saldo = 240}) => FacturaDescuento.fromJson({
      'numero': '0001',
      'total': total,
      'saldo': saldo,
      'con_lineas': true,
    });

const aceite = LineaDescuento(id: 501, producto: 'Aceite', cantidad: 2, precio: 50, subtotal: 100, actual: 45);
const filtro = LineaDescuento(id: 502, producto: 'Filtro', cantidad: 1, precio: 140, subtotal: 140, actual: 140);

void main() {
  group('Las cuentas del descuento (copias de la web)', () {
    test('leerPct entiende «12,5» y «12.5»; r4 redondea sin restos de coma flotante', () {
      expect(leerPct('12,5'), 12.5);
      expect(leerPct('12.5'), 12.5);
      expect(leerPct('5 %'), 5);
      expect(leerPct(''), 0);
      expect(leerPct('abc'), 0);
      expect(r4(0.1 + 0.2), 0.3);
      expect(pctTexto(12.5), '12,5 %');
      expect(pctTexto(5), '5 %');
    });

    test('el % general lleva hasta 5 decimales, cortados y no redondeados, y el monto a céntimos como el servidor (30 oct 2026)', () {
      expect(cortarPct('12,2545678'), '12.25456', reason: 'se corta en el quinto, sin redondear');
      expect(cortarPct('12,'), '12.');
      expect(cortarPct('7'), '7');
      expect(leerPctGeneral('12,2545678'), 12.25456);
      expect(leerPctGeneral('0'), 0);
      expect(leerPctGeneral(''), 0);
      expect(pctCampo(12.25456), '12,25456');
      expect(pctCampo(12.5), '12,5');
      expect(pctCampo(5), '5');
      expect(centimos(1000 * 12.2545 / 100), 122.55, reason: '122,545: la coma flotante lo deja en 122,54499…');
      expect(pctTexto(12.2545, decimales: 4), '12,2545 %');
      expect(pctTexto(12.5, decimales: 4), '12,5 %');
    });

    test('la rebaja de un producto sale del precio de lista y se rebaja desde el de hoy, como el servidor', () {
      // Lista $50, vendido a $45 (un 10 % del POS): un 20 % deja el precio en $40, rebaja $5 por unidad y no $10.
      expect(rebajaDe(aceite, 20), 10);
      expect(rebajaDe(aceite, 10), 0, reason: 'ya lleva ese 10 %: no cambia');
      expect(rebajaDe(aceite, 5), 0, reason: 'menos de lo que ya lleva: nunca sube el precio');
      expect(rebajaDe(filtro, 5), 7);
      expect(yaLleva(aceite), 10);
      expect(yaLleva(filtro), 0);
    });

    test('el general se aplica por el monto sobre el TOTAL; no pasa del saldo ni del 100 %', () {
      final f = factura();
      final k = calcularDescuento(f: f, tipo: 'general', monto: '30,00', lineas: const [], pctLinea: const {});
      expect(k.monto, 30);
      expect(k.pct, 12.5);
      expect(k.ok, isTrue);
      expect(calcularDescuento(f: f, tipo: 'general', monto: '300', lineas: const [], pctLinea: const {}).err, 'Supera el saldo de la factura (\$240,00).');
      expect(calcularDescuento(f: factura(total: 100, saldo: 150), tipo: 'general', monto: '120', lineas: const [], pctLinea: const {}).err, 'No puede pasar del 100 %.');
      expect(calcularDescuento(f: f, tipo: 'general', monto: '', lineas: const [], pctLinea: const {}).ok, isFalse);
    });

    test('por producto suma las rebajas y dice cuándo no cambia nada o pasa del 100 %', () {
      final f = factura();
      final k = calcularDescuento(f: f, tipo: 'producto', monto: '', lineas: const [aceite, filtro], pctLinea: const {501: '20', 502: ''});
      expect(k.monto, 10);
      expect(k.lineas.single.lineId, 501);
      expect(k.lineas.single.pct, 20);
      expect(k.err, '');
      expect(calcularDescuento(f: f, tipo: 'producto', monto: '', lineas: const [aceite], pctLinea: const {501: '10'}).err,
          'Esos productos ya llevan ese descuento: no cambia nada.');
      expect(calcularDescuento(f: f, tipo: 'producto', monto: '', lineas: const [aceite], pctLinea: const {501: '120'}).err, 'Ningún producto puede pasar del 100 %.');
    });

    test('las fechas salen como dd/mm/aaaa, vengan como vengan', () {
      expect(fechaDescuento('2026-10-10'), '10/10/2026');
      expect(fechaDescuento('01/10/2026'), '01/10/2026');
      expect(fechaDescuento('2026-10-01 10:00:00'), '01/10/2026');
      expect(fechaDescuento(''), '');
    });
  });

  group('El estado de la solicitud', () {
    test('cliente, facturas con su filtro, el descuento del día propuesto y los dos sentidos del % y los \$', () async {
      final pedidos = <http.Request>[];
      final e = DescuentoEstado(api: Api(cliente: servidorDescuento(pedidos: pedidos)), local: AlmacenEnMemoria(), conv: 55);
      await e.cargarClientes();
      expect(e.clientes, hasLength(2));
      expect(pedidos.last.url.path, endsWith('/api/chat/v1/descuento/clientes'));
      expect(pedidos.last.url.queryParameters['q'], '', reason: 'sin texto, los que deben primero');

      await e.elegirCliente(e.clientes!.first);
      expect(e.facturas, hasLength(4));
      expect(e.cuantas('todas'), 4);
      expect(e.cuantas('vencidas'), 2);
      expect(e.cuantas('valery'), 1);
      e.elegirFiltro('valery');
      expect(e.filtradas.single.numero, 'V-0450');

      expect(await e.elegirFactura('0001'), isNull);
      expect(e.factura!.sugeridoPct, 5);
      expect(e.pct, '5', reason: 'el descuento del día se propone, como en CxC2');
      expect(e.monto, '12,00');
      e.escribirMonto('30');
      expect(e.pct, '12,5');
      e.escribirPct('10');
      expect(e.monto, '24,00');

      // Por producto: el descuento del día va en las líneas que estén en 0.
      e.elegirTipo('producto');
      expect(e.pctLinea, {501: '5', 502: '5'});
      expect(e.calculo.monto, 7, reason: 'al aceite un 5 % no le cambia nada; al filtro, \$7');
      e.aplicarATodas('20');
      expect(e.calculo.monto, 38);
      expect(e.saldoAlProcesar, 202);

      e.escribirMotivo('Pagó');
      expect(e.faltanLetras, 1);
      expect(e.puedeEnviar, isFalse, reason: 'el motivo es obligatorio: 5 letras');
      e.escribirMotivo('Pagó de contado');
      expect(e.puedeEnviar, isTrue);
      expect(await e.enviar(), isTrue);
      expect(jsonDecode(pedidos.last.body), {
        'contact_id': 9,
        'invoice_no': '0001',
        'tipo': 'producto',
        'observacion': 'Pagó de contado',
        'conversacion_id': 55,
        'detalle': [
          {'line_id': 501, 'pct': 20.0},
          {'line_id': 502, 'pct': 20.0},
        ],
      });
      expect(pedidos.last.headers['content-type'], startsWith('application/json'));
      expect(e.avisoParaElChat, '🏷️ Solicitud de descuento #77 enviada');
      e.dispose();
    });

    test('una de Valery sin productos solo admite el general; lo que el servidor rechaza se queda con su mensaje', () async {
      final pedidos = <http.Request>[];
      final e = DescuentoEstado(api: Api(cliente: servidorDescuento(pedidos: pedidos)), local: AlmacenEnMemoria());
      await e.cargarClientes();
      await e.elegirCliente(e.clientes!.first);
      expect(await e.elegirFactura('V-0450'), isNull);
      expect(e.factura!.conLineas, isFalse);
      expect(e.pct, '', reason: 'sin descuento del día que proponer');
      e.elegirTipo('producto');
      expect(e.tipo, 'general');

      e.escribirMonto('10');
      e.escribirMotivo('rechazar esta');
      expect(await e.enviar(), isFalse);
      expect(e.errEnvio, 'No se pudo registrar el descuento: supera el saldo.');
      expect(e.hecho, isNull);
      expect(jsonDecode(pedidos.last.body), {
        'contact_id': 9,
        'invoice_no': 'V-0450',
        'tipo': 'general',
        'observacion': 'rechazar esta',
        'conversacion_id': 0,
        'pct': 10.0,
        'monto': 10.0,
      });
      expect(await e.elegirFactura('NO-EXISTE'), 'Esa factura ya no tiene saldo o no es de este cliente.');
      e.dispose();
    });
  });

  group('La pantalla', () {
    testWidgets('de punta a punta: cliente, factura con su filtro, el descuento, el motivo y enviado', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final pedidos = <http.Request>[];
      final local = AlmacenEnMemoria();
      final api = Api(cliente: servidorDescuento(pedidos: pedidos));
      String? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => resultado = await abrirDescuento(ctx, api: api, local: local, conv: 55),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      // 1. El cliente.
      expect(find.text('¿A qué cliente?'), findsOneWidget);
      expect(find.text('Los que deben, primero'), findsOneWidget);
      expect(find.text('Repuestos C.A. · Vend. Ana'), findsOneWidget);
      expect(find.text('\$340,00'), findsOneWidget);
      expect(find.text('Al día'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'luis');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Resultados'), findsOneWidget);
      expect(find.text('Taller El Tornillo'), findsNothing);
      await tester.tap(find.byTooltip('Borrar la búsqueda'));
      await tester.pumpAndSettle();
      expect(find.text('Taller El Tornillo'), findsOneWidget);
      await tester.tap(find.text('Taller El Tornillo'));
      await tester.pumpAndSettle();

      // 2. La factura, con su filtro y sus marcas.
      expect(find.text('¿Qué factura?'), findsOneWidget);
      expect(find.text('Taller El Tornillo · debe \$340,00'), findsOneWidget);
      expect(find.text('Del 01/10/2026 · vence 10/10/2026'), findsOneWidget);
      expect(find.text('Vencida · 17 días'), findsOneWidget);
      expect(find.text('Valery'), findsNWidgets(2), reason: 'la pestaña y la marca de la factura migrada');
      expect(find.text('Sin productos'), findsOneWidget);
      expect(find.text('\$5,00 en descuento por revisar'), findsOneWidget);
      expect(find.text('\$20,00 en cobros por revisar'), findsOneWidget);
      expect(find.text('Número repetido: pídelo desde CxC2'), findsOneWidget);
      await tester.tap(find.text('Vencidas'));
      await tester.pumpAndSettle();
      expect(find.text('0002'), findsNothing);
      expect(find.text('0001'), findsOneWidget);
      await tester.tap(find.text('0001'));
      await tester.pumpAndSettle();

      // 3. La factura entera y el descuento: el del día ya propuesto.
      expect(find.text('¿Cuánto descuento?'), findsOneWidget);
      expect(find.text('Factura 0001 · Taller El Tornillo'), findsOneWidget);
      expect(find.text('Contado · Divisa'), findsOneWidget);
      expect(find.text('Lo que compró'), findsOneWidget);
      expect(find.text('Entregar en la tienda'), findsOneWidget);
      expect(find.text('Factura emitida'), findsOneWidget);
      await tester.tap(find.text('La factura'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que compró'), findsNothing, reason: 'plegada');
      expect(local.datos['ghm_dsc_factura_abierta'], '0', reason: 'el teléfono lo recuerda');

      expect(find.text('Descuento del día: 5 %'), findsOneWidget);
      expect(find.widgetWithText(TextField, '12,00'), findsOneWidget);
      expect(find.textContaining('quedaría con un saldo de \$228,00', findRichText: true), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '12,00'), '300');
      await tester.pump();
      expect(find.text('Supera el saldo de la factura (\$240,00).'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '300'), '30');
      await tester.pump();
      expect(find.widgetWithText(TextField, '12,5'), findsOneWidget, reason: 'el % sale del monto');
      expect(find.text('−\$30,00'), findsOneWidget, reason: 'en el botón de seguir');

      // Por producto, y de vuelta al general sin perder lo escrito.
      await tester.tap(find.text('Por producto'));
      await tester.pumpAndSettle();
      expect(find.text('Ya lleva 10 %'), findsOneWidget);
      expect(find.text('No cambia'), findsOneWidget);
      // Los totales van al final: la lista no construye lo que no se ve, hay que bajar hasta ellos (y volver a subir).
      await tester.dragUntilVisible(find.text('Saldo al procesarlo'), find.byType(Scrollable).first, const Offset(0, -200));
      expect(find.text('Saldo al procesarlo'), findsOneWidget);
      expect(find.text('\$233,00'), findsOneWidget);
      await tester.dragUntilVisible(find.text('General'), find.byType(Scrollable).first, const Offset(0, 200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '30'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      // 4. Revisar y el motivo.
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('Descuento · no es un pago'), findsOneWidget);
      expect(find.text('Descuento general · 12,5 % de la factura'), findsOneWidget);
      expect(find.text('\$210,00'), findsOneWidget);
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      expect(pedidos.where((r) => r.method == 'POST'), isEmpty, reason: 'sin motivo no sale');
      await tester.enterText(find.byType(TextField), 'Pagó');
      await tester.pump();
      expect(find.text('Quien lo verifica no estuvo con el cliente: cuéntale qué se acordó. Faltan 1 letra.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Pagó de contado');
      await tester.pump();
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();

      // 5. Enviado.
      expect(find.text('Solicitud #77 enviada'), findsOneWidget);
      expect(find.text('Su ficha quedó en el grupo «GHM OIL Ana»: ahí verás cuándo la verifiquen y la procesen.'), findsOneWidget);
      expect(jsonDecode(pedidos.last.body), {
        'contact_id': 9,
        'invoice_no': '0001',
        'tipo': 'general',
        'observacion': 'Pagó de contado',
        'conversacion_id': 55,
        'pct': 12.5,
        'monto': 30.0,
      });
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
      expect(resultado, '🏷️ Solicitud de descuento #77 enviada');
    });

    testWidgets('«atrás» retrocede un paso y, en el primero, cierra sin aviso', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final api = Api(cliente: servidorDescuento());
      String? resultado = 'sin cerrar';
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => resultado = await abrirDescuento(ctx, api: api, local: AlmacenEnMemoria()),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Taller El Tornillo'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué factura?'), findsOneWidget);
      await tester.tap(find.byTooltip('Paso anterior'));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué cliente?'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
      expect(resultado, isNull, reason: 'no se envió nada: el chat no dice nada');
    });
  });
}
