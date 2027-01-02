import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/flujo_caja.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/flujo_caja_iconos.dart';
import 'package:chat_ghm/ui/flujo_caja_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _datosBase({
  String canalActivo = '',
  bool flujoCerrado = false,
}) =>
    {
      'ok': true,
      'periodo': {'clave': 'hoy', 'etiqueta': 'Hoy · 10/12/2026', 'desde': '2026-12-10', 'hasta': '2026-12-10'},
      'tasa': {'vigente': 48.50, 'origen': 'gastos'},
      'por_aprobar': 2,
      'modo_saldos': 'actual',
      'canal_activo': canalActivo,
      'resumen': {
        'ingresos_usd': 1450.00,
        'ingresos_bs': 24250.00,
        'egresos_usd': 320.00,
        'egresos_bs': 9700.00,
        'salidas_usd': 320.00,
        'salidas_bs': 9700.00,
        'neto_usd': 1130.00,
        'neto_bs': 14550.00,
        'movimientos': 2,
        'total_disponible_usd': 5420.50,
        'total_disponible_bs': 128400.00,
      },
      'cierres_dia': {
        'fecha_ref': '2026-12-10',
        'flujo': {
          'fecha': '2026-12-10',
          'fecha_etiqueta': 'Hoy',
          'cerrado': flujoCerrado,
          'cerrado_por': flujoCerrado ? 'Jesús' : '',
          'por_aprobar_dia': 0,
          'pdf_url': flujoCerrado ? '/gastos/cierre-dia/77/pdf' : null,
        },
        'cobros_efectivo': {
          'fecha': '2026-12-10',
          'cerrado': false,
          'n_cobros': 0,
          'total_dolares': 0.0,
          'total_bs_efec': 0.0,
          'dias_pendientes': ['2026-12-09'],
          'pdf_url': null,
        },
      },
      'canales': [
        {'slug': 'dolarEfectivo', 'nombre': '\$ efectivo', 'moneda': 'usd', 'grupo': 'usd', 'por_periodo': false, 'saldo': 1250.0, 'ing_rango': 800.0, 'egr_rango': 100.0},
        {'slug': 'zelle', 'nombre': 'Zelle', 'moneda': 'usd', 'grupo': 'usd', 'por_periodo': false, 'saldo': 4170.5, 'ing_rango': 650.0, 'egr_rango': 220.0},
        {'slug': 'bdv', 'nombre': 'BDV', 'moneda': 'bs', 'grupo': 'bs', 'por_periodo': false, 'saldo': 128400.0, 'ing_rango': 24250.0, 'egr_rango': 9700.0},
        {'slug': 'facturadoCredito', 'nombre': 'Facturado a crédito', 'moneda': 'usd', 'grupo': 'referencia', 'por_periodo': true, 'saldo': 900.0, 'ing_rango': 0.0, 'egr_rango': 0.0},
      ],
      'top_categorias': [
        {'id': 10, 'nombre': 'Servicios públicos', 'color': '#0ea5e9', 'total_usd': 220.0, 'pct': 68.8},
        {'id': 11, 'nombre': 'Fletes', 'color': '#f97316', 'total_usd': 100.0, 'pct': 31.2},
      ],
      'movimientos': [
        {
          'id': 501,
          'tipo': 'debito',
          'tipo_label': 'Egreso',
          'signo': -1,
          'origen_label': 'Manual',
          'fecha': '2026-12-10',
          'fecha_grupo': 'Hoy · 10/12',
          'hora': '10:35 a. m.',
          'descripcion': 'Pago de electricidad sede central',
          'canal_nombre': 'BDV',
          'canal_moneda': 'bs',
          'forma_pago_label': 'Pago Móvil',
          'banco': 'BDV Corriente',
          'categoria': 'Servicios públicos',
          'categoria_color': '#0ea5e9',
          'referencia': 'REF-889912',
          'total_bs': 9700.0,
          'monto_usd': 200.0,
          'tasa': 48.50,
          'comision': 29.10,
          'usuario': 'Jesús',
          'aprobacion': 'por_aprobar',
          'soportes': [
            {'url': '/uploads/gastos_comprobantes/2026-12/comp_1.pdf', 'es_pdf': true},
          ],
        },
        {
          'id': 502,
          'tipo': 'credito',
          'tipo_label': 'Ingreso',
          'signo': 1,
          'origen_label': 'Manual',
          'fecha': '2026-12-10',
          'fecha_grupo': 'Hoy · 10/12',
          'hora': '09:15 a. m.',
          'descripcion': 'Reposición de caja chica',
          'canal_nombre': 'Zelle',
          'canal_moneda': 'usd',
          'forma_pago_label': 'Zelle',
          'monto_usd': 650.0,
          'total_bs': 0.0,
          'usuario': 'Admin',
          'aprobacion': 'aprobado',
          'soportes': [],
        },
      ],
      'paginacion': {'pagina': 1, 'total': 2, 'hay_mas': false},
    };

Map<String, dynamic> _inicioBase({bool flujoCerrado = false}) => {
      'ok': true,
      'hoy': '2026-12-10',
      'tasa': 48.50,
      'tasa_gastos_hoy': 48.50,
      'permisos': {
        'crear': true,
        'ver_resumen': true,
        'ver_ingresos': true,
        'ver_egresos': true,
        'ver_reembolsos': true,
        'aprobar_egresos': true,
        'ver_aprobar': true,
        'cerrar_dia': true,
        'revertir_cierre': true,
        'ver_cobros_efectivo': true,
        'cerrar_cobros_efectivo': true,
      },
      'categorias': [
        {'id': 10, 'nombre': 'Tiendas GHM', 'color': '#0ea5e9'},
        {'id': 11, 'nombre': 'Vehículos', 'color': '#f97316'},
      ],
      'tipos_retiro': [
        {'clave': 'egreso', 'label': 'Egreso', 'cuenta_gasto_final': true},
        {'clave': 'retiro', 'label': 'Retiro', 'cuenta_gasto_final': false},
        {'clave': 'reembolso', 'label': 'Reembolso', 'cuenta_gasto_final': false},
        {'clave': 'pago_atrasado', 'label': 'Pago atrasado', 'cuenta_gasto_final': true},
        {'clave': 'deposito_bancario_hm', 'label': 'Depósito bancario HM', 'cuenta_gasto_final': false},
      ],
      'cuentas': [
        {'id': 1, 'nombre': 'BDV Corriente', 'numero': '010200001234'},
      ],
      'formas': [
        {
          'clave': 'pago_movil',
          'label': 'Pago Móvil',
          'moneda': 'bs',
          'banco': true,
          'ingreso': true,
          'egreso': true,
          'efectivo': false,
          'comision_egr': true,
          'banco_lbl_egr': 'Banco origen',
          'banco_lbl_ing': 'Banco destino',
        },
        {
          'clave': 'divisas',
          'label': '\$ Efectivo',
          'moneda': 'usd',
          'banco': false,
          'ingreso': true,
          'egreso': true,
          'efectivo': true,
          'comision_egr': false,
          'banco_lbl_egr': null,
          'banco_lbl_ing': null,
        },
      ],
      'gastos_fijos': [
        {
          'id': 3,
          'nombre': 'Internet oficina',
          'descripcion': 'Servicio fibra óptica mensual',
          'categoria_id': 10,
          'forma_pago': 'pago_movil',
          'monto_bs': 1000.0,
          'monto_usd': 0.0,
          'dia_pago': 10,
        },
      ],
      'datos_iniciales': _datosBase(flujoCerrado: flujoCerrado),
    };

http.Response _jsonResp(Map<String, dynamic> m, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(m)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Widget _envolver(Widget hijo, {double escala = 1.0}) {
  return MaterialApp(
    locale: const Locale('es', 'VE'),
    supportedLocales: const [Locale('es', 'VE'), Locale('es')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (ctx, child) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(escala)),
      child: child!,
    ),
    home: hijo,
  );
}

void main() {
  test('fcComisionBancaria y fcResolverUrlArchivo coinciden con el backend', () {
    expect(fcComisionBancaria(0), 0.0);
    expect(fcComisionBancaria(100), 2.0); // mínimo Bs 2,00
    expect(fcComisionBancaria(10000), 30.0); // 0.3%

    final r1 = fcResolverUrlArchivo('/gastos/cierre-dia/77/pdf');
    expect(r1.requiereToken, isTrue);
    expect(r1.url, endsWith('/api/chat/v1/gastos/cierre-dia/77/pdf'));

    final r2 = fcResolverUrlArchivo('/gastos/cierre-cobros-efectivo/12/pdf');
    expect(r2.requiereToken, isTrue);
    expect(r2.url, endsWith('/api/chat/v1/gastos/cierre-cobros-efectivo/12/pdf'));

    final r3 = fcResolverUrlArchivo('/uploads/gastos_comprobantes/2026-12/foto.jpg');
    expect(r3.requiereToken, isFalse);
  });

  testWidgets('1. BotonFlujoCajaPanel carga resumen y pinta neto + pendientes', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/resumen')) {
          return _jsonResp({
            'ok': true,
            'movs_hoy': 6,
            'neto_usd': 1250.40,
            'por_aprobar': 2,
            'cerrado_hoy': false,
          });
        }
        return http.Response('{}', 404);
      }),
    );

    var tocado = false;
    await tester.pumpWidget(
      _envolver(
        Scaffold(
          body: SizedBox(
            width: 180,
            child: BotonFlujoCajaPanel(api: api, vez: 1, alTocar: () => tocado = true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Flujo de caja'), findsOneWidget);
    expect(find.text('+\$1.250'), findsOneWidget);
    expect(find.text('6 movs hoy · 2 por aprobar'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('boton_flujo_caja_panel')));
    expect(tocado, isTrue);
  });

  testWidgets('2. FlujoCajaPantalla renderiza KPIs, canales, filtros y detalle de movimiento', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final queriesDatos = <Map<String, String>>[];
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/inicio')) {
          return _jsonResp(_inicioBase());
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/datos')) {
          queriesDatos.add(req.url.queryParameters);
          return _jsonResp(_datosBase(canalActivo: req.url.queryParameters['canal'] ?? ''));
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(_envolver(FlujoCajaPantalla(api: api)));
    await tester.pumpAndSettle();

    final mainScroll = find.byType(Scrollable).first;
    expect(find.text('Flujo de caja'), findsWidgets);
    expect(find.text('Flujo neto'), findsNothing);
    expect(find.text('+\$1.130,00'), findsNothing);
    expect(find.text('Resumen'), findsOneWidget);
    expect(find.text('Total ingresos'), findsOneWidget);
    expect(find.text('Total gastos'), findsOneWidget);
    expect(find.text('Bancos: saldo hoy'), findsOneWidget);
    expect(find.text('2 egresos por aprobar'), findsOneWidget);

    // Tocar canal Zelle filtra `/datos?canal=zelle`
    final canalZelle = find.byKey(const ValueKey('canal_zelle'));
    await tester.ensureVisible(canalZelle);
    await tester.pumpAndSettle();
    await tester.tap(canalZelle);
    await tester.pumpAndSettle();
    expect(queriesDatos.any((q) => q['canal'] == 'zelle'), isTrue);

    // Verificar gastos por origen y tocar movimiento #501 para abrir detalle
    final catTop = find.byKey(const ValueKey('cat_top_10'));
    await tester.scrollUntilVisible(catTop, 200, scrollable: mainScroll);
    expect(find.text('Gastos por origen'), findsOneWidget);
    expect(find.text('Servicios públicos'), findsWidgets);

    final filaMov = find.byKey(const ValueKey('mov_501'));
    await tester.scrollUntilVisible(filaMov, 200, scrollable: mainScroll);
    await tester.ensureVisible(filaMov);
    await tester.pumpAndSettle();
    await tester.tap(filaMov);
    await tester.pumpAndSettle();

    expect(find.text('Egreso #501'), findsOneWidget);
    expect(find.text('Origen'), findsOneWidget);
    expect(find.text('REF-889912'), findsOneWidget);
    expect(find.text('Abrir soporte PDF'), findsOneWidget);
  });

  testWidgets('3. Hoja de registro diferenciado calcula comisión 0.3% y oculta categoría en Ingreso', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/inicio')) {
          return _jsonResp(_inicioBase());
        }
        return _jsonResp(_datosBase());
      }),
    );

    await tester.pumpWidget(_envolver(FlujoCajaPantalla(api: api)));
    await tester.pumpAndSettle();

    // Abrir hoja en modo Egreso
    await tester.tap(find.byKey(const ValueKey('btn_dock_egreso')));
    await tester.pumpAndSettle();

    expect(find.text('Nuevo egreso'), findsOneWidget);
    expect(find.text('Orígenes *'), findsOneWidget);
    expect(find.text('Tipo de retiro *'), findsOneWidget);
    expect(find.byKey(const ValueKey('reg_categoria')), findsOneWidget);
    expect(find.byKey(const ValueKey('reg_tipo_retiro')), findsOneWidget);
    expect(find.byKey(const ValueKey('reg_tipo_retiro_info')), findsNothing);
    expect(find.byKey(const ValueKey('reg_gasto_fijo')), findsOneWidget);

    // Elegir Tipo de retiro = Retiro muestra aviso de que no cuenta como gasto final
    final sheetScroll = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('reg_tipo_retiro')), 150, scrollable: sheetScroll);
    await tester.tap(find.byKey(const ValueKey('reg_tipo_retiro')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retiro').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reg_tipo_retiro_info')), findsOneWidget);

    // Ingresar Bs 1000 en Pago Móvil -> debe mostrar comisión 0.3% (Bs 3,00)
    final campoBs = find.byKey(const ValueKey('reg_monto_bs'));
    await tester.scrollUntilVisible(campoBs, 180, scrollable: sheetScroll);
    await tester.enterText(campoBs, '1000');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('reg_comision_aviso')), 120, scrollable: sheetScroll);
    expect(find.byKey(const ValueKey('reg_comision_aviso')), findsOneWidget);
    expect(find.textContaining('Bs 3,00'), findsOneWidget);

    // Subir hasta el inicio de la hoja sin cerrar el BottomSheet y cambiar a Ingreso
    tester.state<ScrollableState>(sheetScroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Ingreso'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo ingreso'), findsOneWidget);
    expect(find.byKey(const ValueKey('reg_categoria')), findsNothing);
    expect(find.byKey(const ValueKey('reg_tipo_retiro')), findsNothing);
    expect(find.byKey(const ValueKey('reg_tipo_retiro_info')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('reg_observacion')), 180, scrollable: sheetScroll);
    expect(find.byKey(const ValueKey('reg_observacion')), findsOneWidget);
  });

  testWidgets('4. Hoja de cierres diarios permite cerrar y reabrir Flujo y ver Pagos físicos', (tester) async {
    var flujoCerrado = false;
    var cierreFlujoPost = false;
    var revertirPost = false;
    var cierreEfecPost = false;

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/inicio')) {
          return _jsonResp(_inicioBase(flujoCerrado: flujoCerrado));
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/datos')) {
          return _jsonResp(_datosBase(flujoCerrado: flujoCerrado));
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/cierre-flujo/resumen')) {
          return _jsonResp({
            'ok': true,
            'fecha_label': '10/12/2026',
            'ya_cerrado': flujoCerrado,
            'puede_cerrar': !flujoCerrado,
            'por_aprobar_dia': 0,
            'n_movs': 2,
            'tasa': 48.50,
            'totales': {'ingresos_usd': 1450, 'egresos_usd': 320, 'ingresos_bs': 24250, 'egresos_bs': 9700},
            'canales': [
              {'nombre': 'BDV', 'moneda': 'bs', 'inicial': 100000, 'ingresos': 24250, 'egresos': 9700, 'final': 114550},
            ],
            if (flujoCerrado)
              'cierre': {
                'id': 77,
                'cerrado_por': 'Jesús',
                'cerrado_en': '04:00 p. m.',
                'n_movs': 2,
                'pdf_url': '/gastos/cierre-dia/77/pdf',
                'soportes': [],
              },
          });
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/cierre-flujo/cerrar')) {
          cierreFlujoPost = true;
          flujoCerrado = true;
          return _jsonResp({'ok': true, 'msg': 'Flujo cerrado con éxito.'});
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/cierre-flujo/77/revertir')) {
          revertirPost = true;
          flujoCerrado = false;
          return _jsonResp({'ok': true, 'msg': 'Cierre revertido.'});
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/cierre-efectivo/resumen')) {
          return _jsonResp({
            'ok': true,
            'fecha_label': '10/12/2026',
            'ya_cerrado': false,
            'puede_cerrar': true,
            'pendientes': ['2026-12-09'],
            'datos': {'n_cobros': 0, 'total_dolares': 0, 'total_bs_efec': 0, 'pendientes_recibir': 0, 'cobros': []},
          });
        }
        if (req.url.path.endsWith('/mi-panel/flujo-caja/cierre-efectivo/cerrar')) {
          cierreEfecPost = true;
          return _jsonResp({'ok': true, 'msg': 'Pagos físicos cerrados.'});
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(_envolver(FlujoCajaPantalla(api: api)));
    await tester.pumpAndSettle();

    // Abrir hoja de cierres
    final filaFlujo = find.byKey(const ValueKey('fila_cierre_flujo'));
    await tester.scrollUntilVisible(filaFlujo, 180, scrollable: find.byType(Scrollable).first);
    await tester.tap(filaFlujo);
    await tester.pumpAndSettle();

    // Cerrar flujo del día
    await tester.tap(find.byKey(const ValueKey('btn_confirmar_cierre_flujo')));
    await tester.pumpAndSettle();
    expect(cierreFlujoPost, isTrue);
    expect(find.text('Flujo cerrado · 10/12/2026'), findsOneWidget);

    // Reabrir flujo con motivo
    final sheetScroll = find.byType(Scrollable).last;
    final btnRev = find.byKey(const ValueKey('btn_toggle_reabrir'));
    await tester.scrollUntilVisible(btnRev, 160, scrollable: sheetScroll);
    await tester.tap(btnRev);
    await tester.pumpAndSettle();
    final txtMot = find.byKey(const ValueKey('txt_motivo_reabrir'));
    await tester.scrollUntilVisible(txtMot, 160, scrollable: sheetScroll);
    await tester.enterText(txtMot, 'Faltó un soporte');
    final btnConf = find.byKey(const ValueKey('btn_confirmar_reabrir'));
    await tester.scrollUntilVisible(btnConf, 120, scrollable: sheetScroll);
    await tester.tap(btnConf);
    await tester.pumpAndSettle();
    expect(revertirPost, isTrue);

    // Cambiar a pestaña Pagos físicos y cerrar día en $0,00
    await tester.tap(find.text('Pagos físicos'));
    await tester.pumpAndSettle();
    expect(find.text('Pendiente 09/12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('btn_confirmar_cierre_efectivo')));
    await tester.pumpAndSettle();
    expect(cierreEfecPost, isTrue);
  });

  testWidgets('5. Modo nocturno + pantalla estrecha 360dp @ 1.3x sin overflow', (tester) async {
    final eraNocturno = Apariencia.instancia.nocturno;
    if (!eraNocturno) Apariencia.instancia.alternar();
    addTearDown(() {
      if (Apariencia.instancia.nocturno != eraNocturno) {
        Apariencia.instancia.alternar();
      }
    });

    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/inicio')) {
          return _jsonResp(_inicioBase());
        }
        return _jsonResp(_datosBase());
      }),
    );

    await tester.pumpWidget(_envolver(FlujoCajaPantalla(api: api), escala: 1.3));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Flujo de caja'), findsWidgets);

    // Desplazar hasta abajo verificando que canales, categorías y movimientos tampoco desbordan
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('6. fcResolverMarcaBanco identifica bancos por slug, nombre y código SUDEBAN', () {
    expect(fcResolverMarcaBanco(slug: 'dolarEfectivo'), FcMarcaBanco.efectivoUsd);
    expect(fcResolverMarcaBanco(slug: 'bsEfectivo'), FcMarcaBanco.efectivoBs);
    expect(fcResolverMarcaBanco(slug: 'zelle'), FcMarcaBanco.zelle);
    expect(fcResolverMarcaBanco(slug: 'binance'), FcMarcaBanco.binance);
    expect(fcResolverMarcaBanco(slug: 'banescoPanama'), FcMarcaBanco.banescoPanama);
    expect(fcResolverMarcaBanco(slug: 'banescoVzla'), FcMarcaBanco.banesco);
    expect(fcResolverMarcaBanco(slug: 'bdv'), FcMarcaBanco.bdv);
    expect(fcResolverMarcaBanco(slug: 'cashea'), FcMarcaBanco.cashea);
    expect(fcResolverMarcaBanco(nombre: 'Cuenta Principal', numeroCuenta: '0105-0011-2233'), FcMarcaBanco.mercantil);
    expect(fcResolverMarcaBanco(nombre: 'Corriente Empresa', numeroCuenta: '010800001111'), FcMarcaBanco.provincial);
    expect(fcResolverMarcaBanco(nombre: 'Bancamiga Jurídica'), FcMarcaBanco.bancamiga);
    expect(fcResolverMarcaBanco(nombre: 'BNC Corriente'), FcMarcaBanco.bnc);
    expect(fcResolverMarcaBanco(slug: 'facturadoCredito'), FcMarcaBanco.facturadoCredito);
    expect(fcResolverMarcaBanco(slug: 'reembolsos'), FcMarcaBanco.reembolsos);
    expect(fcResolverMarcaBanco(slug: 'otros'), FcMarcaBanco.otros);
  });

  testWidgets('7. FlujoCajaPantalla renderiza iconos de Dólares, Bs y Otros y los iconos de cada banco', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/flujo-caja/inicio')) {
          return _jsonResp(_inicioBase());
        }
        return _jsonResp(_datosBase());
      }),
    );

    await tester.pumpWidget(_envolver(FlujoCajaPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tab_grupo_usd')), findsOneWidget);
    expect(find.byKey(const ValueKey('tab_grupo_bs')), findsOneWidget);
    expect(find.byKey(const ValueKey('tab_grupo_otros')), findsOneWidget);
    expect(find.byType(FcIconoGrupoMoneda), findsNWidgets(3));
    expect(find.byType(FcIconoBanco), findsWidgets);

    // Cambiar entre pestañas Bs y Otros · Período
    await tester.ensureVisible(find.byKey(const ValueKey('tab_grupo_bs')));
    await tester.tap(find.byKey(const ValueKey('tab_grupo_bs')));
    await tester.pumpAndSettle();
    expect(find.text('BDV'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('tab_grupo_otros')));
    await tester.tap(find.byKey(const ValueKey('tab_grupo_otros')));
    await tester.pumpAndSettle();
    expect(find.text('Facturado a crédito'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
