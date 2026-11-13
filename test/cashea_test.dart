import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/cashea_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/cashea.dart';
import 'package:chat_ghm/pantallas/cashea_pago.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «Cashea» de Mi panel (app 0.9.8, 29 oct 2026), contra lo que arman `MiPanelAppController::casheaInicio`,
// `CasheaPanelController::resumen` y `CasheaController` (`datos`, `facturas`, `pagos`, `tasa`, `registrarPago`) por las
// rutas del token, con la forma de `App\Cashea\Cuenta` y `Ventas`.

const hoy = '2026-10-29';

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> inicioJson({bool puedePagar = true}) => {
      'ok': true,
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHM TIENDA CENTRO'},
        {'id': 5, 'nombre': 'GHM TIENDA ESTE'},
      ],
      'puede_pagar': puedePagar,
      'decimal': ',',
      'hoy': hoy,
    };

Map<String, dynamic> semanaJson(String lunes, String etiqueta, String cobro,
        {required double financiado, double pagado = 0, double ajustes = 0, double historico = 0, int facturas = 3, required String clave, required String texto, int dias = 0}) =>
    {
      'lunes': lunes,
      'etiqueta': etiqueta,
      'cobro': cobro,
      'facturas': facturas,
      'financiado': financiado,
      'historico': historico,
      'pagado': pagado,
      'ajustes': ajustes,
      'saldo': double.parse((financiado - pagado - ajustes).toStringAsFixed(2)),
      'estado': {'clave': clave, 'texto': texto, 'dias': dias},
    };

final semanasDelMes = [
  semanaJson('2026-10-12', '12 al 18 oct', '19 al 25 oct', financiado: 1200, pagado: 779.75, clave: 'vencida', texto: 'Vencida', dias: 4),
  semanaJson('2026-10-19', '19 al 25 oct', '26 oct al 1 nov', financiado: 610.15, clave: 'por_cobrar', texto: 'Por cobrar'),
  semanaJson('2026-10-26', '26 oct al 1 nov', '2 al 8 nov', financiado: 500, clave: 'en_curso', texto: 'En curso', facturas: 2),
];

/// `Cuenta::semanasConSaldo`: sin `cobro` ni las sumas, de la más vieja a la más nueva.
final semanasConSaldo = [
  for (final s in semanasDelMes) {'lunes': s['lunes'], 'etiqueta': s['etiqueta'], 'saldo': s['saldo'], 'estado': s['estado']},
];

/// `CasheaController::datos`, con la semana y la tienda que pidió la pantalla (el servidor las deja limpias).
Map<String, dynamic> datosJson(Map<String, String> q) => {
      'periodo': {
        'periodo': q['periodo'] ?? 'mes',
        'ref': q['ref'] ?? hoy,
        'desde': q['periodo'] == 'rango' ? (q['desde'] ?? hoy) : '2026-09-28',
        'hasta': q['periodo'] == 'rango' ? (q['hasta'] ?? hoy) : '2026-11-01',
        'titulo': q['periodo'] == 'rango' ? 'Rango de fechas' : 'Octubre 2026',
        'rango': 'lun 28 sep al dom 1 nov',
        'anterior': q['periodo'] == 'rango' ? null : '2026-09-01',
        'siguiente': q['periodo'] == 'rango' ? null : '2026-11-01',
        'semana': q['semana'],
      },
      'solo_grupo': !conTienda(q) && q.containsKey('q'),
      'estimado': conTienda(q),
      'deuda': {
        'total': 1530.4,
        'vencido': 420.25,
        'vencido_semanas': 1,
        'vencido_dias_max': 4,
        'por_cobrar': 610.15,
        'por_cobrar_etiqueta': '19 al 25 oct',
        'en_curso': 500,
        'en_curso_etiqueta': '26 oct al 1 nov',
        'ultimo_pago': {'fecha': '2026-10-20', 'usd': 980.5, 'bs': 35000},
      },
      'semanas': semanasDelMes,
      // `Ventas::diasDeLaSemana`: solo en «Día». [hoy] es jueves: viernes, sábado y domingo aún no llegan.
      'dias_semana': q['periodo'] == 'dia'
          ? [
              for (final (f, v, n) in const [
                ('2026-10-26', 120.5, 2),
                ('2026-10-27', 0.0, 0),
                ('2026-10-28', 310.0, 3),
                ('2026-10-29', 80.25, 1),
                ('2026-10-30', 0.0, 0),
                ('2026-10-31', 0.0, 0),
                ('2026-11-01', 0.0, 0),
              ])
                {'fecha': f, 'financiado': v, 'facturas': n, 'futuro': f.compareTo(hoy) > 0},
            ]
          : null,
      'ventas': {
        'indicadores': {
          'facturas': 12,
          'facturado': 4200,
          'financiado': 2310.4,
          'inicial': 1889.6,
          'ticket': 350,
          'financia_por_ticket': 192.53,
          'ubicaciones': 2,
          'con_devolucion': 1,
          'devuelto': 40,
        },
        'por_ubicacion': [
          {'ubicacion': 'GHM TIENDA CENTRO', 'financiado': 1500},
          {'ubicacion': 'GHM TIENDA ESTE', 'financiado': 810.4},
        ],
        'por_dia': [],
        'tendencia': [
          for (final (l, v) in const [
            ('2026-09-07', 0.0),
            ('2026-09-14', 320.0),
            ('2026-09-21', 410.0),
            ('2026-09-28', 0.0),
            ('2026-10-05', 640.0),
            ('2026-10-12', 1200.0),
            ('2026-10-19', 610.15),
            ('2026-10-26', 500.0),
          ])
            {'lunes': l, 'financiado': v},
        ],
        'contado_vs_cashea': {
          'contado': {'facturas': 40, 'monto': 9800},
          'cashea': {'facturas': 12, 'monto': 4200, 'financiado': 2310.4, 'inicial': 1889.6, 'con_inicial': 9},
        },
      },
      'cuenta': {'pagado': 779.75, 'ajustes': 0, 'pagos': 1, 'bs': 27900.5, 'demora': 6.4},
    };

Map<String, dynamic> facturaJson({required int id, required String factura, required String cliente, double cashea = 192.5, double total = 350, bool historico = false, double devuelto = 0}) => {
      'id': id,
      'fecha': '2026-10-21 15:10:00',
      'factura': factura,
      'cliente': cliente,
      'documento': 'V-12345678',
      'telefono': '0414-555 12 34',
      'location_id': 4,
      'ubicacion': 'GHM TIENDA CENTRO',
      'total': total,
      'cashea': cashea,
      'inicial': total - cashea,
      'orden': 'CSH-998877',
      'lunes': '2026-10-19',
      'devuelto': devuelto,
      'historico': historico,
      'porcentaje': (cashea / total * 100).round(),
      'semana': '19 al 25 oct',
    };

Map<String, dynamic> facturasJson(int pagina) => pagina == 1
    ? {
        'filas': [
          facturaJson(id: 1, factura: 'F-1001', cliente: 'María Pérez'),
          facturaJson(id: 2, factura: 'F-0990', cliente: 'José Díaz', historico: true, devuelto: 40),
        ],
        'total': 3,
        'pagina': 1,
        'por_pagina': 2,
      }
    : {
        'filas': [facturaJson(id: 3, factura: 'F-0985', cliente: 'Carlos Ruiz', cashea: 350)],
        'total': 3,
        'pagina': 2,
        'por_pagina': 2,
      };

Map<String, dynamic> pagosJson({bool puedePagar = true}) => {
      'pagos': [
        {
          'id': 9,
          'tipo': 'pago',
          'fecha': '2026-10-20',
          'monto_bs': 28535.31,
          'tasa': 36.5957,
          'monto_usd': 779.75,
          'referencia': '00123',
          'motivo': null,
          'nota': 'Transferencia BNC',
          'soporte_url': 'https://sistema.grupohmvenezuela.com/uploads/cashea_pagos/a.jpg',
          'registro': 'Ana Pérez',
          'anulado': null,
          'semanas': [
            {'lunes': '2026-10-12', 'etiqueta': '12 al 18 oct', 'monto': 779.75},
          ],
        },
        {
          'id': 8,
          'tipo': 'pago',
          'fecha': '2026-10-19',
          'monto_bs': 1000,
          'tasa': 36.5,
          'monto_usd': 27.4,
          'referencia': '00999',
          'motivo': null,
          'nota': null,
          'soporte_url': null,
          'registro': 'Ana Pérez',
          'anulado': {'fecha': '2026-10-21', 'por': 'Henry Maurera', 'motivo': 'repetido'},
          'semanas': [
            {'lunes': '2026-10-12', 'etiqueta': '12 al 18 oct', 'monto': 27.4},
          ],
        },
        {
          'id': 7,
          'tipo': 'ajuste',
          'fecha': '2026-10-18',
          'monto_bs': null,
          'tasa': null,
          'monto_usd': 12,
          'referencia': null,
          'motivo': 'Devolución que Cashea no paga',
          'nota': null,
          'soporte_url': null,
          'registro': 'Ana Pérez',
          'anulado': null,
          'semanas': [
            {'lunes': '2026-10-05', 'etiqueta': '5 al 11 oct', 'monto': 12},
          ],
        },
      ],
      'semanas_con_saldo': semanasConSaldo,
      'puede_pagar': puedePagar,
    };

/// `Cuenta::pagos` de una tienda: los montos siguen siendo los reales, y cada pago y cada semana llevan su parte (aquí, el
/// 40 %) en `estimado`. Las semanas con saldo no cambian: son del grupo.
Map<String, dynamic> pagosDeTiendaJson({bool puedePagar = true}) {
  double parte(dynamic v) => double.parse(((v as num) * 0.4).toStringAsFixed(2));
  final r = pagosJson(puedePagar: puedePagar);
  return {
    ...r,
    'pagos': [
      for (final p in r['pagos'] as List)
        {
          ...p as Map,
          'estimado': {'usd': parte(p['monto_usd']), 'bs': p['monto_bs'] == null ? null : parte(p['monto_bs'])},
          'semanas': [
            for (final s in p['semanas'] as List) {...s as Map, 'estimado': parte(s['monto'])},
          ],
        },
    ],
  };
}

/// Lo que contesta el servidor de mentira con las rutas de Cashea (y Mi panel).
http.Response responder(http.Request r, {bool puedePagar = true, Map<String, dynamic>? resumen, http.Response? inicio}) {
  final ruta = r.url.path;
  final q = r.url.queryParameters;
  if (ruta.endsWith('/mi-panel/datos')) {
    return respuestaJson({
      'ok': true,
      'datos': {
        'secciones': {'metas': false, 'pedidos': false, 'cashea': true},
        'pedidos': [],
        'filtros': {},
        'solicitudes': [],
        'presupuestos': [],
        'descuentos': [],
        'asistencias': null,
        'mi_aviso': null,
      },
      'conv_propia': 40,
      'pasos': {},
      'inventario_por_hacer': {},
    });
  }
  if (ruta.endsWith('/mi-panel/cashea/resumen')) return respuestaJson(resumen ?? {'total': 12345.6, 'vencido': 420.25, 'vencido_semanas': 1});
  if (ruta.endsWith('/mi-panel/cashea/inicio')) return inicio ?? respuestaJson(inicioJson(puedePagar: puedePagar));
  if (ruta.endsWith('/mi-panel/cashea/datos')) return respuestaJson(datosJson(q));
  if (ruta.endsWith('/mi-panel/cashea/facturas')) return respuestaJson(facturasJson(int.tryParse(q['pagina'] ?? '1') ?? 1));
  if (ruta.endsWith('/mi-panel/cashea/pagos') && r.method == 'GET') {
    return respuestaJson(conTienda(q) ? pagosDeTiendaJson(puedePagar: puedePagar) : pagosJson(puedePagar: puedePagar));
  }
  if (ruta.endsWith('/mi-panel/cashea/tasa')) return respuestaJson({'fecha': q['fecha'], 'tasa': 36.5957});
  return respuestaJson({'success': true, 'msg': 'Pago registrado', 'id': 10});
}

/// La API contra [responder], que apunta lo que se le pide.
Api apiCashea(List<http.Request> pedidas, {bool puedePagar = true, Map<String, dynamic>? resumen, http.Response? inicio}) {
  return Api(cliente: MockClient((r) async {
    pedidas.add(r);
    return responder(r, puedePagar: puedePagar, resumen: resumen, inicio: inicio);
  }));
}

/// Deja que lleguen las respuestas del servidor de mentira (fuera de `testWidgets`).
Future<void> soltar() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

List<http.Request> de(List<http.Request> pedidas, String fin) => [for (final r in pedidas) if (r.url.path.endsWith(fin)) r];

Finder get lista => find.byType(Scrollable).first;

/// Lleva [f] a la mitad de arriba de la pantalla, debajo de la barra y las pestañas fijas, que lo taparían (bajando
/// hasta encontrarlo si todavía no está construido).
Future<void> verEnMedio(WidgetTester t, Finder f) async {
  // `scrollUntilVisible` acaba con un salto sin pintar: medir antes de pintar daría la posición de antes del salto.
  await t.pumpAndSettle();
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(f, 200, scrollable: lista);
    await t.pumpAndSettle();
  }
  final pos = t.state<ScrollableState>(lista).position;
  final y = t.getRect(f.first).top;
  pos.jumpTo(math.min(pos.maxScrollExtent, math.max(0.0, pos.pixels + y - 300)));
  await t.pumpAndSettle();
}

Future<void> arriba(WidgetTester t) async {
  t.state<ScrollableState>(lista).position.jumpTo(0);
  await t.pumpAndSettle();
}

/// Toca una pestaña. Con la letra ancha de las pruebas, la cabecera fija queda por debajo de la pantalla hasta que se
/// baja: al final de la página está siempre a la vista (pegada arriba).
Future<void> tocarPestana(WidgetTester t, String nombre) async {
  final pos = t.state<ScrollableState>(lista).position;
  pos.jumpTo(pos.maxScrollExtent);
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(Tab, nombre));
  await t.pumpAndSettle();
}

/// Elige [nombre] en el selector de tienda (la página tiene que estar arriba: el selector no sigue a las pestañas).
/// Lo que el servidor acota a tiendas: una (`ubicacion=4`) o varias (`ubicacion[0]=4&ubicacion[1]=5`).
bool conTienda(Map<String, String> q) => q.keys.any((k) => k == 'ubicacion' || k.startsWith('ubicacion['));

/// Abre la hoja de las tiendas, deja marcadas solo [nombres] («Todas las tiendas» = ninguna) y toca «Ver».
Future<void> elegirTiendas(WidgetTester t, List<String> nombres) async {
  await verEnMedio(t, find.byKey(const ValueKey('cz-tiendas')));
  await t.tap(find.byKey(const ValueKey('cz-tiendas')));
  await t.pumpAndSettle();
  await t.tap(find.text('Todas las tiendas').last);
  await t.pumpAndSettle();
  for (final n in nombres) {
    if (n == 'Todas las tiendas') continue;
    await t.tap(find.text(n).last);
    await t.pump();
  }
  await t.tap(find.byKey(const ValueKey('cz-tiendas-ver')));
  await t.pumpAndSettle();
}

Future<void> elegirTienda(WidgetTester t, String nombre) => elegirTiendas(t, [nombre]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  group('Como la página de la web, sin preguntar al servidor', () {
    test('los montos, los porcentajes y las fechas', () {
      expect(czUsd(1234.5), '\$1.234,50');
      expect(czUsd(-1), '−\$1,00', reason: 'una semana pagada de más');
      expect(czUsd(-0.001), '\$0,00');
      expect(czBs(35000), 'Bs 35.000,00');
      expect(czTasa(36.5), '36,50');
      expect(czTasa(36.5957), '36,5957');
      expect(czCompacto(950), '\$950');
      expect(czCompacto(12345), '\$12 mil');
      expect(czCompacto(1500000), '\$1,50 M', reason: 'como la web: NF2 y quitar solo «,00»');
      expect(czCompacto(2000000), '\$2 M');
      expect(czPctTxt(czPct(1889.6, 4200)), '45 %');
      expect(czPctTxt(12.5), '12,5 %');
      expect(czPct(1, 0), 0);
      expect(czPlural(1, 'semana', 'semanas'), '1 semana');
      expect(czPlural(1200, 'factura', 'facturas'), '1.200 facturas');
      expect(czFechaCorta('2026-10-20', hoy), '20 oct');
      expect(czFechaCorta('2025-12-03 10:00:00', hoy), '3 dic 2025', reason: 'de otro año, con el año');
      expect(czHora('2026-10-28 15:10:00'), '3:10 p. m.');
      expect(czHora('2026-10-28 00:05:00'), '12:05 a. m.');
      expect(czHora('2026-10-28'), '');
      expect(czLunesDe(hoy), '2026-10-26');
      expect(czLunesDe('2026-10-26'), '2026-10-26');
      expect(czEtiquetaSemana('2026-10-26'), '26 oct al 1 nov');
      expect(czEtiquetaSemana('2026-11-16'), '16 al 22 nov');
      expect(czFechaLarga('2026-10-05'), '05/10/2026');
      expect(czEscalaBonita(0), 100);
      expect(czEscalaBonita(80), 100);
      expect(czEscalaBonita(1500), 2000);
      expect(czEscalaBonita(2310.4), 2500);
      expect(czEscalaBonita(4100), 5000);
    });

    test('los montos se teclean como en una caja registradora y viajan sin miles, con el decimal de la sesión', () {
      expect(czDigitos('1.234,56'), 123456);
      expect(czDigitos('00'), 0);
      expect(czDeEnteros(123456, 2), '1.234,56');
      expect(czDeEnteros(365957, 4), '36,5957');
      expect(czDeEnteros(5, 2), '0,05');
      expect(czDeEnteros(0, 2), '');
      expect(textoServidor(123456, 2, ','), '1234,56', reason: 'num_uf() lee «1.234,56» como miles: sin ellos');
      expect(textoServidor(365957, 4, ','), '36,5957', reason: 'un «36.5957» con miles «.» serían 365.957');
      expect(textoServidor(365957, 4, '.'), '36.5957');
      expect(textoServidor(5, 2, ','), '0,05');
      final m = MascaraCz(2);
      expect(m.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '1234567')).text, '12.345,67');
      expect(m.formatEditUpdate(const TextEditingValue(text: '12.345,67'), const TextEditingValue(text: '12.345,6')).text, '1.234,56',
          reason: 'borrar quita el último dígito');
      expect(m.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '00')).text, '');
      expect(MascaraCz(4).formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '365957')).text, '36,5957');
    });

    test('el % de la inicial es el resto de lo que financia Cashea; sin total, no hay', () {
      expect(czPctInicial({'total': 350, 'porcentaje': 55}), 45);
      expect(czPctInicial({'total': 350, 'porcentaje': 100}), 0);
      expect(czPctInicial({'total': 0, 'porcentaje': 0}), 0, reason: 'una factura en 0 no tiene inicial del 100 %');
    });

    test('el soporte: foto o PDF, y su tipo', () {
      expect(czTipoSoporte('captura.JPG'), 'image/jpeg');
      expect(czTipoSoporte('a.png'), 'image/png');
      expect(czTipoSoporte('a.webp'), 'image/webp');
      expect(czTipoSoporte('recibo.pdf'), 'application/pdf');
      expect(czTipoSoporte('a.gif'), isNull);
      expect(czTipoSoporte('sin_extension'), isNull);
    });

    test('de noche y de día, todo texto de la página a 4,5:1 sobre su fondo', () {
      void revisar(String modo) {
        final pares = <String, (Color, Color)>{
          'gris sobre el fondo': (czGris, czFondo),
          'gris sobre la tarjeta': (czGris, czTarjeta),
          'gris sobre el suelo': (czGris, czSuelo),
          'tinta 2 sobre el suelo': (czTinta2, czSuelo),
          'tinta 2 sobre la pista (en curso)': (czTinta2, czPista),
          'tinta sobre el fondo': (czTinta, czFondo),
          'tinta sobre la tarjeta': (czTinta, czTarjeta),
          'la pestaña elegida': (czSobreTinta, czTinta),
          'vencida': (czRojo, czRojoVelo),
          'saldo vencido sobre la tarjeta': (czRojo, czTarjeta),
          'pagada': (czVerde, czVerdeVelo),
          'el aviso azul': (czAzul, czAzulVelo),
          'Cashea N %': (czAmTexto, czAmVelo),
          'la tinta sobre el amarillo': (czTintaFija, czAmarillo),
          'el texto de la tarjeta negra': (const Color(0xFF8D8C83), czNegro),
          'el aviso del botón de Mi panel': (const Color(0xFF4A4200), czAmarillo),
        };
        for (final p in pares.entries) {
          expect(Paleta.contraste(p.value.$1, p.value.$2), greaterThanOrEqualTo(4.5), reason: '$modo: ${p.key}');
        }
      }

      revisar('de día');
      Apariencia.instancia.ponerModo('nocturno');
      revisar('de noche');
    });
  });

  group('El estado de la página', () {
    test('«Día»: pide ese día, abre otro de la semana y pasa a la semana entera', () async {
      final pedidas = <http.Request>[];
      final e = CasheaEstado(apiCashea(pedidas));
      await e.abrir();
      await soltar();
      expect(e.diasSemana, isEmpty, reason: 'solo viene en «Día»');

      e.ponerPeriodo('dia');
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'dia', 'ref': hoy});
      expect(e.diasSemana.length, 7);

      final antes = de(pedidas, '/mi-panel/cashea/datos').length;
      e.abrirDia(hoy);
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antes, reason: 'el que ya está abierto no se vuelve a pedir');

      e.abrirDia('2026-10-28');
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'dia', 'ref': '2026-10-28'});
      expect(e.urlReporte('/mi-panel/cashea/excel').toString(), endsWith('/mi-panel/cashea/excel?periodo=dia&ref=2026-10-28'), reason: 'el Excel sale de ese día');

      e.verSemanaEntera('2026-10-26');
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'semana', 'ref': '2026-10-26'});
      expect(e.diasSemana, isEmpty);
    });

    test('el inicio, los filtros como la web y lo que se vuelve a pedir', () async {
      final pedidas = <http.Request>[];
      final e = CasheaEstado(apiCashea(pedidas));
      final avisos = <String>[];
      e.alAvisar = avisos.add;
      await e.abrir();
      expect(e.iniciado, isTrue);
      expect(e.hoy, hoy);
      expect(e.decimal, ',');
      expect([for (final u in e.ubicaciones) u.nombre], ['GHM TIENDA CENTRO', 'GHM TIENDA ESTE']);
      expect(e.puedePagar, isTrue);
      expect(de(pedidas, '/mi-panel/cashea/datos').single.url.queryParameters, {'periodo': 'mes', 'ref': hoy});
      expect(e.deuda['total'], 1530.4);
      expect(e.anterior, '2026-09-01');
      expect(e.puedeSiguiente, isFalse, reason: 'noviembre empieza después de hoy');

      // La tienda: lo vendido se acota; lo que no se ve, cuando se abra.
      e.ponerUbicaciones([4]);
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'mes', 'ref': hoy, 'ubicacion': '4'});
      expect(de(pedidas, '/mi-panel/cashea/facturas'), isEmpty);
      expect(e.nombreUbicacion, 'GHM TIENDA CENTRO');

      e.irA(PestanaCashea.facturas);
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/facturas').single.url.queryParameters, {'periodo': 'mes', 'ref': hoy, 'ubicacion': '4', 'pagina': '1'});
      expect(e.facturas.length, 2);
      expect(e.facTotal, 3);
      await e.cargarFacturas(mas: true);
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['pagina'], '2');
      expect([for (final f in e.facturas) f['factura']], ['F-1001', 'F-0990', 'F-0985']);

      // Buscar: hasta 80 letras, sin espacios de más, y acota también lo vendido.
      e.buscar('  Pérez ');
      await soltar();
      expect(e.q, 'Pérez');
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters['q'], 'Pérez');
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['q'], 'Pérez');
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['pagina'], '1');
      e.buscar('x' * 100);
      expect(e.q.length, 80);
      e.buscar('');
      await soltar();

      // «Ver sus pagos» de una semana: la semana como filtro y la pestaña Pagos.
      e.verSemana('2026-10-19', PestanaCashea.pagos);
      await soltar();
      expect(e.pestana, PestanaCashea.pagos);
      expect(de(pedidas, '/mi-panel/cashea/pagos').last.url.queryParameters['semana'], '2026-10-19');
      expect(e.semana, '2026-10-19', reason: 'el servidor la devolvió limpia');
      expect(e.etiquetaDe('2026-10-19'), '19 al 25 oct');
      expect(e.pagos.length, 3);

      // Las flechas: sin semana, y el siguiente no pasa de hoy.
      final antes = de(pedidas, '/mi-panel/cashea/datos').length;
      e.mover(1);
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antes);
      e.mover(-1);
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'mes', 'ref': '2026-09-01', 'ubicacion': '4'});

      // El rango: la referencia vuelve a hoy y las fechas viajan.
      e.ponerPeriodo('rango');
      e.ponerRango('2026-10-01', '2026-10-15');
      await soltar();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters,
          {'periodo': 'rango', 'ref': hoy, 'desde': '2026-10-01', 'hasta': '2026-10-15', 'ubicacion': '4'});
      expect(e.seMueve, isFalse);
      expect(e.urlReporte('/mi-panel/cashea/excel').toString(), endsWith('/mi-panel/cashea/excel?periodo=rango&ref=$hoy&desde=2026-10-01&hasta=2026-10-15&ubicacion=4'));
      expect(e.urlReporte('/mi-panel/cashea/semana/2026-10-19/pdf').toString(),
          endsWith('/mi-panel/cashea/semana/2026-10-19/pdf?periodo=rango&ref=$hoy&desde=2026-10-01&hasta=2026-10-15&ubicacion=4'),
          reason: 'el estado de cuenta sale de la tienda elegida, como en la web');

      // Varias: viajan como lista, en el orden de la lista de tiendas y no en el que se marcaron; los reportes, igual.
      final antesVarias = de(pedidas, '/mi-panel/cashea/datos').length;
      e.ponerUbicaciones([5, 4, 5]);
      await soltar();
      expect(e.elegidas, [4, 5]);
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antesVarias + 1);
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters,
          {'periodo': 'rango', 'ref': hoy, 'desde': '2026-10-01', 'hasta': '2026-10-15', 'ubicacion[0]': '4', 'ubicacion[1]': '5'});
      expect(e.nombreUbicacion, 'GHM TIENDA CENTRO y GHM TIENDA ESTE');
      expect(e.tiendasDeDatos, 2);
      expect(e.urlReporte('/mi-panel/cashea/excel').toString(), endsWith('&ubicacion%5B0%5D=4&ubicacion%5B1%5D=5'),
          reason: 'PHP lee «ubicacion%5B0%5D» como la lista ubicacion[0]');
      e.ponerUbicaciones([4, 5]);
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antesVarias + 1, reason: 'las mismas: no se vuelve a pedir');

      e.ponerUbicaciones([]);
      await soltar();
      expect(e.urlReporte('/mi-panel/cashea/semana/2026-10-19/pdf').queryParameters.keys.where((k) => k.startsWith('ubicacion')), isEmpty);
      expect(e.tiendasDeDatos, 0);
      expect(avisos, isEmpty);
    });

    test('lo pintado lleva el nombre de la tienda que se pidió, no el del filtro, que cambia antes', () async {
      var freno = Completer<void>()..complete();
      final e = CasheaEstado(Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/datos')) await freno.future;
        return responder(r);
      })));
      await e.abrir();
      expect(e.estimado, isFalse);
      expect(e.tiendaDeDatos, '');

      e.ponerUbicaciones([4]);
      await soltar();
      expect(e.estimado, isTrue);
      expect(e.tiendaDeDatos, 'GHM TIENDA CENTRO');

      // De una tienda a otra: hasta que llega lo nuevo, los números son de la primera.
      freno = Completer<void>();
      e.ponerUbicaciones([5]);
      await soltar();
      expect(e.nombreUbicacion, 'GHM TIENDA ESTE');
      expect(e.tiendaDeDatos, 'GHM TIENDA CENTRO');
      freno.complete();
      await soltar();
      expect(e.tiendaDeDatos, 'GHM TIENDA ESTE');

      // A «Todas»: con el filtro vacío, el título se quedaría en «Cashea le debe a ».
      freno = Completer<void>();
      e.ponerUbicaciones([]);
      await soltar();
      expect(e.estimado, isTrue);
      expect(e.tiendaDeDatos, 'GHM TIENDA ESTE');
      freno.complete();
      await soltar();
      expect(e.estimado, isFalse);
      expect(e.tiendaDeDatos, '');
    });

    test('con algo ya pintado, un fallo no vacía la pantalla: se avisa abajo', () async {
      var falla = false;
      final e = CasheaEstado(Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
        if (falla) return respuestaJson({'message': 'Server Error'}, 500);
        return respuestaJson(datosJson(r.url.queryParameters));
      })));
      final avisos = <String>[];
      e.alAvisar = avisos.add;
      await e.abrir();
      falla = true;
      await e.cargarDatos();
      expect(e.datos, isNotNull);
      expect(e.errorDatos, isNull);
      expect(avisos, ['El servidor dio un error. Prueba otra vez.']);
      await e.cargarDatos(silencio: true);
      expect(avisos.length, 1, reason: 'al volver a la app se pone al día callada');
    });

    test('sin el permiso, el inicio lo dice en español', () async {
      final e = CasheaEstado(Api(cliente: MockClient((r) async => respuestaJson({'message': 'Unauthorized action.'}, 403))));
      await e.abrir();
      expect(e.iniciado, isFalse);
      expect(e.errorInicio, 'Tu rol no tiene el módulo Cashea.');
    });

    test('el botón de Mi panel: sin señal, sin número', () async {
      expect(await pedirResumenCashea(apiCashea([])), (total: 12345.6, vencido: 420.25, semanas: 1));
      final sinRed = Api(cliente: MockClient((r) async => throw const SocketException('sin red')));
      expect(await pedirResumenCashea(sinRed), isNull);
    });

    test('el pago: la tasa del día, el reparto de la más vieja a la más nueva, lo que falta y lo que se manda', () async {
      final pedidas = <http.Request>[];
      var respuesta = respuestaJson({'success': true, 'msg': 'Pago registrado', 'id': 10});
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return r.method == 'POST' ? respuesta : responder(r);
      }));
      final e = PagoCasheaEstado(api: api, hoy: hoy, decimal: ',', filtros: const {'periodo': 'mes', 'ref': hoy});
      expect(e.estado.texto, 'Buscando las semanas que tienen saldo…');
      await e.abrir();
      expect(de(pedidas, '/mi-panel/cashea/tasa').single.url.queryParameters, {'fecha': hoy});
      expect(de(pedidas, '/mi-panel/cashea/pagos').single.url.queryParameters, {'periodo': 'mes', 'ref': hoy});
      expect(e.tasa, 365957);
      expect(e.semanas.length, 3);
      expect(e.estado.texto, 'Escribe los Bs y la tasa para saber cuánto es en \$.');
      expect(e.escrito, isFalse);

      // Bs 36.595,70 a 36,5957 son $1.000: va primero a lo vencido, después a lo que se cobra esta semana.
      e.ponerBs(3659570);
      expect(e.total, 100000);
      expect(e.reparto, [42025, 57975, 0]);
      expect(e.estado.texto, 'Repartido \$1.000,00 de \$1.000,00. Escribe la referencia del banco para guardar.');
      e.ponerReferencia('  00123  ');
      expect(e.estado.texto, 'Repartido \$1.000,00 de \$1.000,00. Adjunta el soporte del pago para guardar.');

      // A mano: la web dice qué está mal.
      e.ponerReparto(0, 50000);
      expect(e.estado.texto, 'La semana del 12 al 18 oct solo debe \$420,25: baja ese monto.');
      expect(e.estado.mal, isTrue);
      e.ponerReparto(0, 30000);
      expect(e.estado.texto, 'Falta repartir \$120,25 de \$1.000,00.');
      expect(e.estado.mal, isFalse);
      e.ponerReparto(2, 30000);
      expect(e.estado.texto, 'Te pasaste por \$179,75: baja alguna semana.');
      expect(e.estado.mal, isTrue);
      // A mano, cambiar el total ya no reparte solo…
      e.ponerBs(3659571);
      expect(e.reparto, [30000, 57975, 30000]);
      e.ponerBs(3659570);
      // …hasta que se pide.
      e.repartirSolo();
      expect(e.reparto, [42025, 57975, 0]);
      expect(e.manual, isFalse);

      final dir = await Directory.systemTemp.createTemp('cashea');
      addTearDown(() => dir.delete(recursive: true));
      final gif = File('${dir.path}/x.gif')..writeAsBytesSync([1, 2, 3]);
      expect(await e.ponerSoporte(gif, 'x.gif'), 'Ese archivo no sirve de soporte: usa una foto, una captura o un PDF.');
      final foto = File('${dir.path}/captura.jpg')..writeAsBytesSync(List<int>.filled(2048, 7));
      expect(await e.ponerSoporte(foto, 'captura.jpg'), isNull);
      expect(e.estado, (texto: 'Repartido \$1.000,00 de \$1.000,00. Listo para guardar.', listo: true, mal: false));
      expect(e.campos(), {
        'fecha': hoy,
        'monto_bs': '36595,70',
        'tasa': '36,5957',
        'referencia': '00123',
        'nota': '',
        'reparto[2026-10-12]': '420,25',
        'reparto[2026-10-19]': '579,75',
      });

      // Guardado.
      expect(await e.guardar(), 'Pago registrado');
      final envio = pedidas.last;
      expect(envio.method, 'POST');
      expect(envio.url.path, endsWith('/mi-panel/cashea/pagos'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('name="soporte"; filename="captura.jpg"'));
      expect(cuerpo.toLowerCase(), contains('content-type: image/jpeg'));
      expect(cuerpo, contains('name="reparto[2026-10-12]"\r\n\r\n420,25\r\n'));
      expect(cuerpo, contains('name="monto_bs"\r\n\r\n36595,70\r\n'));
      expect(cuerpo, isNot(contains('reparto[2026-10-26]')), reason: 'una semana en cero no va');

      // El bloqueo por cierre pendiente (423), una validación (422 con `errors`), uno de `Pagos` y sin el permiso.
      respuesta = respuestaJson({'success': false, 'msg': 'Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.'}, 423);
      expect(await e.guardar(), isNull);
      expect(e.errorEnvio, 'Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.');
      expect(e.enviando, isFalse);
      respuesta = respuestaJson({'message': 'The given data was invalid.', 'errors': {'soporte': ['Adjunta el soporte del pago']}}, 422);
      expect(await e.guardar(), isNull);
      expect(e.errorEnvio, 'Adjunta el soporte del pago');
      respuesta = respuestaJson({'success': false, 'msg': 'Ese pago ya está registrado (#10)'}, 422);
      expect(await e.guardar(), isNull);
      expect(e.errorEnvio, 'Ese pago ya está registrado (#10)');
      respuesta = respuestaJson({'message': 'Unauthorized action.'}, 403);
      expect(await e.guardar(), isNull);
      expect(e.errorEnvio, 'Tu rol no puede registrar pagos de Cashea.');
      e.ponerNota('Transferencia BNC');
      expect(e.errorEnvio, isNull, reason: 'al cambiar algo, vuelve a decir lo que falta');
      e.dispose();
    });

    test('con una tienda elegida, el pago se reparte igual contra el saldo del grupo', () async {
      final pedidas = <http.Request>[];
      final e = PagoCasheaEstado(api: apiCashea(pedidas), hoy: hoy, decimal: ',', filtros: const {'periodo': 'mes', 'ref': hoy, 'ubicacion': '4'});
      await e.abrir();
      expect(de(pedidas, '/mi-panel/cashea/pagos').single.url.queryParameters['ubicacion'], '4');
      expect([for (final s in e.semanas) s['saldo']], [420.25, 610.15, 500]);
      e.ponerBs(3659570);
      expect(e.reparto, [42025, 57975, 0]);
      e.dispose();
    });

    test('el pago sin semanas con saldo no se puede guardar', () async {
      final e = PagoCasheaEstado(
        api: Api(cliente: MockClient((r) async => r.url.path.endsWith('/tasa') ? respuestaJson({'tasa': 0}) : respuestaJson({'pagos': [], 'semanas_con_saldo': []}))),
        hoy: hoy,
        decimal: ',',
      );
      await e.abrir();
      e.ponerBs(100000);
      e.ponerTasa(365957);
      expect(e.tasaManual, isTrue);
      expect(e.estado.texto, 'No hay semanas con saldo: no hay a qué aplicar el pago.');
      expect(e.puedeGuardar, isFalse);
    });
  });

  group('Las pantallas', () {
    testWidgets('Mi panel: el botón amarillo con lo que debe Cashea y lo vencido, y abre la página', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = apiCashea(pedidas);
      final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
        ..arranque = Arranque.fromJson({
          'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
          'permisos': {},
          'herramientas_propias': [],
        });
      await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
      await tester.pumpAndSettle();
      expect(find.byType(BotonCasheaPanel), findsOneWidget);
      expect(find.text('\$12.346'), findsOneWidget, reason: 'sin céntimos, como la web');
      expect(find.text('\$420,25 vencido'), findsOneWidget);
      expect(find.text('Tu rol todavía no tiene nada que mostrar aquí.'), findsNothing);
      expect(de(pedidas, '/mi-panel/cashea/resumen').length, 1);

      await tester.tap(find.byType(BotonCasheaPanel));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/inicio').length, 1);
      expect(find.text('Cashea le debe al grupo'), findsOneWidget);

      // Al volver, el panel se pone al día y el botón vuelve a pedir su número.
      await tester.tap(find.byTooltip('Volver a Mi panel'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/resumen').length, 2);
    });

    testWidgets('Mi panel sin señal para el resumen: el botón sin número, nunca un 0', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => throw const SocketException('sin red')));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: BotonCasheaPanel(api: api, alTocar: () {}))));
      await tester.pumpAndSettle();
      expect(find.text('Cashea'), findsOneWidget);
      expect(find.text('Lo que debe al grupo'), findsOneWidget);
      expect(find.textContaining('\$'), findsNothing);
    });

    testWidgets('la página: la tarjeta negra, el aviso azul, el periodo y el resumen', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();

      expect(find.text('Cashea le debe al grupo'), findsOneWidget);
      expect(find.text('1.530'), findsOneWidget, reason: 'el entero grande; los céntimos van aparte');
      expect(find.text(',40'), findsOneWidget);
      expect(find.text('1 semana · la más vieja, hace 4 días'), findsOneWidget);
      expect(find.text('Lo vendido del 19 al 25 oct'), findsOneWidget);
      expect(find.text('26 oct al 1 nov · se cobra la próxima'), findsOneWidget);
      expect(find.text('Último pago · 20 oct · Bs 35.000,00'), findsOneWidget);
      expect(find.text('\$980,50'), findsOneWidget);
      expect(
        find.text('Lo vendido en una semana (de lunes a domingo), Cashea lo paga la semana siguiente: esta semana toca cobrar \$610,15, lo vendido del 19 al 25 oct.'),
        findsOneWidget,
      );
      expect(find.text('Octubre 2026'), findsOneWidget);
      expect(find.text('lun 28 sep al dom 1 nov'), findsOneWidget);
      expect(find.text('Todas las tiendas'), findsOneWidget, reason: 'hay dos tiendas de contado');

      await tester.scrollUntilVisible(find.text('12 facturas en 2 tiendas'), 200, scrollable: lista);
      expect(find.text('Inicial en la tienda'), findsOneWidget);
      expect(find.text('45 %'), findsOneWidget);
      expect(find.text('55 %'), findsOneWidget);
      expect(find.text('1 · \$40,00'), findsOneWidget, reason: 'las devoluciones');

      // La gráfica: tocar una columna enseña su globo (la del centro es la cuarta de ocho, la del 28 sep, sin ventas).
      await verEnMedio(tester, find.byKey(const Key('cz_grafica')));
      await tester.tap(find.byKey(const Key('cz_grafica')));
      await tester.pump();
      expect(find.text('Semana del 28 sep al 4 oct'), findsOneWidget);
      expect(find.text('\$0,00'), findsWidgets);

      await tester.scrollUntilVisible(find.text('Por tienda'), 200, scrollable: lista);
      expect(find.text('GHM TIENDA ESTE'), findsWidgets);
      await tester.scrollUntilVisible(find.text('30 % de lo facturado fue con Cashea', findRichText: true), 200, scrollable: lista);
      // Lo de Cashea en sus dos partes y lo de contado, como la dona del módulo: 16,5 % + 13,5 % de $14.000.
      expect(find.text('Con Cashea · 12 facturas'), findsNothing);
      await tester.scrollUntilVisible(find.text('Contado · 40 facturas'), 200, scrollable: lista);
      expect(find.text('Financiado Cashea · 12 facturas'), findsOneWidget);
      expect(find.text('Inicial del cliente · 9 facturas'), findsOneWidget);
      expect(find.text('\$2.310,40'), findsWidgets);
      expect(find.text('\$1.889,60'), findsWidgets);
      expect(find.text('\$9.800,00'), findsOneWidget);
      final medidor = '${czPctTxt(16.5)} financiado por Cashea, ${czPctTxt(13.5)} de inicial del cliente';
      expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == medidor), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Lo que pagó Cashea'), 200, scrollable: lista);
      await tester.scrollUntilVisible(find.text('6 días'), 200, scrollable: lista);
      expect(find.text('Bs 27.900,50 en transferencias'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Reporte PDF'), 200, scrollable: lista);
      expect(find.text('Excel'), findsOneWidget);

      // Otro periodo: vuelve a pedir con la referencia de hoy.
      await arriba(tester);
      await verEnMedio(tester, find.text('Año'));
      await tester.tap(find.text('Año'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'anio', 'ref': hoy});
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«Día»: la tira de la semana abre un día y pasa a la semana entera', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();
      expect(find.text('La semana día a día'), findsNothing);

      await verEnMedio(tester, find.text('Día'));
      await tester.tap(find.text('Día'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'dia', 'ref': hoy});
      expect(find.text('La semana día a día'), findsOneWidget);
      expect(find.text('Lo financiado por Cashea del 26 oct al 1 nov'), findsOneWidget);
      expect(find.text('Jue 29'), findsOneWidget);
      expect(find.text('aún no llega'), findsNWidgets(3));

      // Un día que aún no llega no se abre.
      final antes = de(pedidas, '/mi-panel/cashea/datos').length;
      await tester.ensureVisible(find.text('Vie 30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vie 30'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antes);

      await tester.ensureVisible(find.text('Mié 28'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mié 28'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'dia', 'ref': '2026-10-28'});

      await verEnMedio(tester, find.text('Ver la semana entera · \$510,75'));
      await tester.tap(find.text('Ver la semana entera · \$510,75'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters, {'periodo': 'semana', 'ref': '2026-10-26'});
      expect(find.text('La semana día a día'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Semanas: la hoja de una semana y «Ver sus facturas»; Facturas: la hoja, «Ver más» y buscar', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();

      await tocarPestana(tester, 'Semanas');
      expect(find.text('3 semanas'), findsOneWidget);
      expect(find.text('Vencida · 4 días'), findsOneWidget);
      expect(find.text('En curso'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Saldo del periodo'), 200, scrollable: lista);
      expect(find.text('\$1.530,40'), findsOneWidget);

      await arriba(tester);
      await verEnMedio(tester, find.text('19 al 25 oct'));
      await tester.tap(find.text('19 al 25 oct'));
      await tester.pumpAndSettle();
      expect(find.text('Semana del 19 al 25 oct'), findsOneWidget);
      expect(find.text('Se cobra del 26 oct al 1 nov'), findsOneWidget);
      expect(find.text('Financiado por Cashea'), findsOneWidget);
      expect(find.text('Estado de cuenta en PDF'), findsOneWidget);
      await tester.ensureVisible(find.text('Ver sus facturas'));
      await tester.tap(find.text('Ver sus facturas'));
      await tester.pumpAndSettle();

      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['semana'], '2026-10-19');
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters['semana'], '2026-10-19');
      expect(find.text('3 facturas'), findsOneWidget);
      expect(find.text('Semana del 19 al 25 oct'), findsWidgets, reason: 'el chip y la cabecera de la lista');
      expect(find.text('María Pérez'), findsOneWidget);
      expect(find.text('Cashea 55 %'), findsWidgets);
      expect(find.text('Inicial ${czPctTxt(45)}'), findsWidgets);
      expect(find.text('Antes del módulo'), findsOneWidget);
      expect(find.text('Devuelto \$40,00'), findsOneWidget);

      await tester.tap(find.text('María Pérez'));
      await tester.pumpAndSettle();
      expect(find.text('Factura F-1001'), findsOneWidget);
      expect(find.text('CSH-998877'), findsOneWidget);
      expect(find.text('V-12345678'), findsOneWidget);
      expect(find.text('Lo que financia Cashea: el 55 % de la factura'), findsOneWidget);
      expect(find.text('\$157,50 · ${czPctTxt(45)}'), findsOneWidget, reason: 'la inicial en la ficha');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('Factura F-1001'), findsNothing);

      await verEnMedio(tester, find.text('Ver 1 más · quedan 1'));
      await tester.tap(find.text('Ver 1 más · quedan 1'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['pagina'], '2');
      expect(find.text('Carlos Ruiz'), findsOneWidget);
      expect(find.text('Cashea 100 %'), findsOneWidget);
      expect(find.text('Inicial ${czPctTxt(0)}'), findsNothing, reason: 'sin inicial no se enseña');
      expect(find.textContaining('Ver '), findsNothing);

      await arriba(tester);
      await verEnMedio(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Pérez');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters['q'], 'Pérez');
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters['q'], 'Pérez');
      await arriba(tester);
      expect(find.text('«Pérez»'), findsOneWidget);

      // Quitar la semana con su ✕.
      await verEnMedio(tester, find.byTooltip('Quitar la semana'));
      await tester.tap(find.byTooltip('Quitar la semana'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/facturas').last.url.queryParameters.containsKey('semana'), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sin tienda todo dice que es del grupo; con una, es suyo y lo pagado se enseña estimado', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();

      const notaGrupo = 'Es la deuda de todo el grupo: Cashea paga todo junto, así que no cambia con el periodo.';
      const notaTienda = 'Estimado: lo financiado es exacto y lo pagado sale de lo que esta tienda financió cada semana, porque Cashea paga todo junto.';
      const semanasGrupo = 'Las semanas son del grupo: no cambian con la búsqueda. Toca una para ver sus facturas, sus pagos y su estado de cuenta.';
      const semanasTienda =
          'Lo financiado es exacto; pagado y saldo son estimados por lo que la tienda financió cada semana. Toca una para ver sus facturas, sus pagos y su estado de cuenta.';

      // Sin tienda.
      expect(find.text('Cashea le debe al grupo'), findsOneWidget);
      expect(find.text(notaGrupo), findsOneWidget);
      expect(find.text(notaTienda), findsNothing);
      await tester.scrollUntilVisible(find.text('Aplicado a las semanas del periodo'), 200, scrollable: lista);
      await tocarPestana(tester, 'Semanas');
      await verEnMedio(tester, find.text(semanasGrupo));
      await tocarPestana(tester, 'Pagos');
      expect(find.text('\$779,75'), findsOneWidget);
      expect(find.text('12 al 18 oct · \$779,75'), findsOneWidget);
      expect(find.text('20 oct · Ref. 00123 · Bs 28.535,31 a 36,5957'), findsOneWidget);
      expect(find.textContaining('Estimado'), findsNothing);

      // Con una: lo de la pestaña que se está viendo se vuelve a pedir ya.
      await arriba(tester);
      await elegirTienda(tester, 'GHM TIENDA CENTRO');
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters['ubicacion'], '4');
      expect(de(pedidas, '/mi-panel/cashea/pagos').last.url.queryParameters['ubicacion'], '4');
      await arriba(tester);
      expect(find.text('Cashea le debe a GHM TIENDA CENTRO'), findsOneWidget);
      expect(find.text('Cashea le debe al grupo'), findsNothing);
      expect(find.text(notaTienda), findsOneWidget);
      expect(find.text(notaGrupo), findsNothing);

      // Pagos: su parte en grande, y el monto real dicho al lado.
      await tocarPestana(tester, 'Pagos');
      expect(find.text('\$311,90'), findsOneWidget);
      expect(find.text('\$779,75'), findsNothing);
      expect(find.text('12 al 18 oct · \$311,90'), findsOneWidget);
      expect(find.text('20 oct · Ref. 00123 · Bs 28.535,31 a 36,5957 · Estimado, de \$779,75'), findsOneWidget);
      expect(find.text('\$10,96'), findsOneWidget, reason: 'el anulado también, tachado');
      expect(find.text('18 oct · Estimado, de \$12,00'), findsOneWidget, reason: 'un ajuste no tiene Bs');

      await tocarPestana(tester, 'Semanas');
      await verEnMedio(tester, find.text(semanasTienda));
      expect(find.text(semanasGrupo), findsNothing);
      await tocarPestana(tester, 'Resumen');
      await tester.scrollUntilVisible(find.text('Lo facturado en las tiendas de contado (GHM TIENDA CENTRO)'), 200, scrollable: lista);
      await tester.scrollUntilVisible(find.text('Estimado, aplicado a las semanas del periodo'), 200, scrollable: lista);

      // Vuelta a todas.
      await arriba(tester);
      await elegirTienda(tester, 'Todas las tiendas');
      await arriba(tester);
      expect(find.text('Cashea le debe al grupo'), findsOneWidget);
      expect(find.text(notaGrupo), findsOneWidget);
      expect(find.textContaining('con la tienda'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('varias tiendas a la vez: la hoja las marca, «Ver» las pide juntas y cerrarla sin «Ver» no cambia nada', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();
      expect(find.text('Todas las tiendas'), findsOneWidget);

      // Marcar sin «Ver» y cerrar con la ✕: no se pide nada.
      final antes = de(pedidas, '/mi-panel/cashea/datos').length;
      await verEnMedio(tester, find.byKey(const ValueKey('cz-tiendas')));
      await tester.tap(find.byKey(const ValueKey('cz-tiendas')));
      await tester.pumpAndSettle();
      expect(find.text('Ver todas las tiendas'), findsOneWidget);
      await tester.tap(find.text('GHM TIENDA ESTE').last);
      await tester.pump();
      expect(find.text('Ver esta tienda'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/datos').length, antes);
      expect(find.text('Todas las tiendas'), findsOneWidget);

      // Las dos: viajan como lista y el título las nombra; la cuenta va al lado del nombre.
      await elegirTiendas(tester, ['GHM TIENDA ESTE', 'GHM TIENDA CENTRO']);
      final q = de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters;
      expect((q['ubicacion[0]'], q['ubicacion[1]'], q.containsKey('ubicacion')), ('4', '5', false));
      expect(find.text('GHM TIENDA CENTRO y GHM TIENDA ESTE'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
      await arriba(tester);
      expect(find.text('Cashea le debe a GHM TIENDA CENTRO y GHM TIENDA ESTE'), findsOneWidget);
      expect(find.text('Estimado: lo financiado es exacto y lo pagado sale de lo que cada tienda financió cada semana, porque Cashea paga todo junto.'),
          findsOneWidget);
      await tester.scrollUntilVisible(find.text('Por tienda'), 200, scrollable: lista);

      // De vuelta a todas.
      await arriba(tester);
      await elegirTiendas(tester, ['Todas las tiendas']);
      expect(de(pedidas, '/mi-panel/cashea/datos').last.url.queryParameters.keys.where((k) => k.startsWith('ubicacion')), isEmpty);
      await arriba(tester);
      expect(find.text('Cashea le debe al grupo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('una tienda que ya no sale en la lista no deja el título a medias', (tester) async {
      telefono(tester);
      final api = apiCashea([]);
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: api, estado: CasheaEstado(api)..elegidas = const [99])));
      await tester.pumpAndSettle();
      expect(find.text('Cashea le debe a esta tienda'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('el estado de cuenta de una semana se pide de la tienda elegida', (tester) async {
      telefono(tester);
      // Baja a la carpeta temporal (path_provider, sin plugin aquí: una carpeta de verdad). El servidor de mentira
      // contesta 500: lo que importa es la URL, y así no se intenta abrir nada con un visor que aquí no existe.
      final tmp = Directory.systemTemp.createTempSync('cashea_pdf_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      const canal = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (_) async => tmp.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return r.url.path.endsWith('/pdf') ? respuestaJson({'message': 'Server Error'}, 500) : responder(r);
      }));
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: api)));
      await tester.pumpAndSettle();
      await elegirTienda(tester, 'GHM TIENDA CENTRO');

      await tocarPestana(tester, 'Semanas');
      await verEnMedio(tester, find.text('19 al 25 oct'));
      await tester.tap(find.text('19 al 25 oct'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Estado de cuenta en PDF'));
      await tester.tap(find.text('Estado de cuenta en PDF'));
      for (var i = 0; i < 100 && de(pedidas, '/pdf').isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(de(pedidas, '/mi-panel/cashea/semana/2026-10-19/pdf').single.url.queryParameters['ubicacion'], '4');
      expect(find.text('El servidor dio un error. Prueba otra vez.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Pagos: la lista, y registrar un pago con la tasa del día y el reparto solo', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea(pedidas))));
      await tester.pumpAndSettle();

      await tocarPestana(tester, 'Pagos');
      expect(find.text('Registrar pago de Cashea'), findsOneWidget);
      expect(find.text('2 pagos y 1 ajuste'), findsOneWidget);
      expect(find.text('20 oct · Ref. 00123 · Bs 28.535,31 a 36,5957'), findsOneWidget);
      expect(find.text('Lo anotó Ana Pérez'), findsWidgets);
      expect(find.text('Ver soporte'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Anulado el 21 oct por Henry Maurera: repetido'), 200, scrollable: lista);
      expect(find.text('Pago anulado'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Motivo: Devolución que Cashea no paga'), 200, scrollable: lista);

      await arriba(tester);
      await verEnMedio(tester, find.text('Registrar pago de Cashea'));
      await tester.tap(find.text('Registrar pago de Cashea'));
      await tester.pumpAndSettle();
      expect(find.text('Registrar pago de Cashea'), findsNWidgets(2), reason: 'el botón y el título de la hoja');
      expect(find.text('29/10/2026'), findsOneWidget);
      expect(find.text('36,5957'), findsOneWidget, reason: 'la tasa BCV del día llega sola');
      expect(find.text('Escribe los Bs y la tasa para saber cuánto es en \$.'), findsOneWidget);
      expect(find.text('Debe \$420,25 · vencida'), findsOneWidget);
      expect(find.text('Debe \$500,00 · en curso'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('cz_bs')), '3659570');
      await tester.pump();
      expect(find.text('36.595,70'), findsOneWidget);
      expect(find.text('Son \$1.000,00', findRichText: true), findsOneWidget);
      expect(find.text('Repartido \$1.000,00 de \$1.000,00. Escribe la referencia del banco para guardar.'), findsOneWidget);
      expect(find.text('420,25'), findsOneWidget);
      expect(find.text('579,75'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('cz_ref')));
      await tester.enterText(find.byKey(const Key('cz_ref')), '00456');
      await tester.pump();
      expect(find.text('Repartido \$1.000,00 de \$1.000,00. Adjunta el soporte del pago para guardar.'), findsOneWidget);
      final guardar = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar pago'));
      expect(guardar.onPressed, isNull, reason: 'sin soporte no se guarda');

      // A mano, una semana de más: lo dice y ofrece volver a repartir.
      await tester.ensureVisible(find.byKey(const Key('cz_rep_0')));
      await tester.enterText(find.byKey(const Key('cz_rep_0')), '50000');
      await tester.pump();
      expect(find.text('La semana del 12 al 18 oct solo debe \$420,25: baja ese monto.'), findsOneWidget);
      await tester.ensureVisible(find.text('Repartir de la semana más vieja a la más nueva'));
      await tester.tap(find.text('Repartir de la semana más vieja a la más nueva'));
      await tester.pump();
      expect(find.text('420,25'), findsOneWidget);

      // Cancelar con algo escrito pregunta antes.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin guardar el pago?'), findsOneWidget);
      await tester.tap(find.text('Salir sin guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Son \$1.000,00', findRichText: true), findsNothing);
      expect(de(pedidas, '/mi-panel/cashea/pagos').where((r) => r.method == 'POST'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('el formulario guarda, la hoja se cierra con el mensaje y la página se pone al día', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = apiCashea(pedidas);
      final pago = PagoCasheaEstado(api: api, hoy: hoy, decimal: ',');
      final dir = Directory.systemTemp.createTempSync('cashea');
      addTearDown(() => dir.deleteSync(recursive: true));
      final foto = File('${dir.path}/captura.jpg')..writeAsBytesSync(List<int>.filled(4096, 7));
      await tester.runAsync(() async {
        await pago.abrir();
        await pago.ponerSoporte(foto, 'captura.jpg');
      });
      String? cerrada;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  cerrada = await showModalBottomSheet<String>(
                    context: context,
                    isScrollControlled: true,
                    enableDrag: false,
                    builder: (_) => PagoCasheaHoja(api: api, hoy: hoy, decimal: ',', estado: pago),
                  );
                },
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Soporte listo'), findsOneWidget);
      expect(find.text('4 KB · toca para cambiarlo'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cz_bs')), '1829785');
      await tester.ensureVisible(find.byKey(const Key('cz_ref')));
      await tester.enterText(find.byKey(const Key('cz_ref')), '00456');
      await tester.pump();
      expect(find.text('Repartido \$500,00 de \$500,00. Listo para guardar.'), findsOneWidget);
      // Leer el soporte y mandarlo es E/S de verdad: se le deja correr a ratos, y entre rato y rato se pinta.
      await tester.tap(find.widgetWithText(FilledButton, 'Guardar pago'));
      for (var i = 0; i < 100 && cerrada == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(cerrada, 'Pago registrado');
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('name="referencia"\r\n\r\n00456\r\n'));
      expect(cuerpo, contains('name="reparto[2026-10-12]"\r\n\r\n420,25\r\n'));
      expect(cuerpo, contains('name="reparto[2026-10-19]"\r\n\r\n79,75\r\n'));
      expect(find.text('Registrar pago de Cashea'), findsNothing);
    });

    testWidgets('sin `cashea.pagos` no hay «Registrar pago»; sin el permiso, la página lo dice', (tester) async {
      telefono(tester);
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea([], puedePagar: false))));
      await tester.pumpAndSettle();
      await tocarPestana(tester, 'Pagos');
      expect(find.text('Registrar pago de Cashea'), findsNothing);
      expect(find.text('2 pagos y 1 ajuste'), findsOneWidget);

      // Otra página, desde cero (con la misma, el estado seguiría siendo el de antes).
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        home: CasheaPantalla(api: apiCashea([], inicio: respuestaJson({'message': 'Tu rol no tiene el módulo Cashea.'}, 403))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Tu rol no tiene el módulo Cashea.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('de noche se pinta entera, con la marca amarilla', (tester) async {
      telefono(tester);
      Apariencia.instancia.ponerModo('nocturno');
      await tester.pumpWidget(MaterialApp(home: CasheaPantalla(api: apiCashea([]))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Cashea le debe al grupo'), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.backgroundColor, pal.fondo);
      for (final t in ['Semanas', 'Facturas', 'Pagos']) {
        await tocarPestana(tester, t);
        expect(tester.takeException(), isNull, reason: t);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });
}
