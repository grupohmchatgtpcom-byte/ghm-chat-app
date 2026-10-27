import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_devoluciones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// `devoluciones` del inicio del proceso, como lo arma `MiPanelAppController::procesoInicio`.
Map<String, dynamic> devJson() => {
      'titulo': 'Devoluciones',
      'ico': '↩️',
      'fondo': '#ffe4e6',
      'tono': '#be123c',
      'ayuda': 'Lo que devuelven los clientes: verificar, aprobar y procesar',
      'vistas': [
        {'clave': 'verificar', 'nombre': 'Por verificar', 'hecho': false},
        {'clave': 'aprobar', 'nombre': 'Por aprobar', 'hecho': false},
        {'clave': 'procesar', 'nombre': 'Por procesar', 'hecho': false},
        {'clave': 'hechas', 'nombre': 'Hechas', 'hecho': true},
      ],
      'conteos': {'verificar': 1, 'aprobar': 2, 'procesar': 0, 'hechas': 6},
      'mias': {'verificar': 0, 'aprobar': 2, 'procesar': 0},
      'max_fotos': 5,
    };

/// Quien SOLO maneja devoluciones: sin pasos del pedido (y `conteos` llega como la lista vacía de PHP).
Map<String, dynamic> inicioJson() => {
      'ok': true,
      'pasos': [],
      'conteos': [],
      'devoluciones': devJson(),
      'conv_propia': 40,
      'dias_hechos': 45,
      'max_fotos': 4,
      'periodos': [
        {'clave': 'todo', 'nombre': 'Todos'},
        {'clave': 'hoy', 'nombre': 'Hoy'},
      ],
    };

/// Una fila de `EnElProceso::lista`.
Map<String, dynamic> filaJson({String tipo = 'contado', List<String> acciones = const ['aprobar', 'rechazar']}) => {
      'id': 31,
      'folio': 'Devolución #31',
      'factura': 'F-0100',
      'cliente': 'Ferretería El Tornillo',
      'tipo': tipo,
      'tipo_label': tipo == 'credito' ? 'Crédito' : 'Contado',
      'monto': 20.0,
      'tienda': 'GHM Maturín',
      'solicitante': 'Ana Pérez',
      'hace': 'Hoy',
      'estado': 'pendiente',
      'estado_label': 'Pendiente',
      'motivo': 'Llegó con la caja rota',
      'nota': '',
      'quien': 'dirección',
      'acciones': acciones,
    };

/// `mi-panel/proceso/devoluciones/datos`.
Map<String, dynamic> listaJson({Map<String, dynamic>? fila}) => {
      'success': true,
      'devoluciones': [fila ?? filaJson()],
      'desde': 0,
      'hay_mas': false,
      'conteos': devJson()['conteos'],
      'conteos_vista': null,
      'mias': devJson()['mias'],
    };

/// `mi-panel/proceso/devoluciones/{id}` (`EnElProceso::detalle`).
Map<String, dynamic> detalleJson({String tipo = 'contado', List<String> acciones = const ['aprobar', 'rechazar'], bool fotos = false}) => {
      'success': true,
      ...filaJson(tipo: tipo, acciones: acciones),
      'lineas': [
        {'id': 5, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2.0, 'unidad': 'Und', 'imagen': null, 'precio': 10.0, 'subtotal': 20.0},
      ],
      'historial': [
        {'label': 'Solicitada', 'quien': 'Ana Pérez', 'cuando': '27/10 10:48', 'notas': '', 'fotos': []},
      ],
      'fotos': [],
      'factura_info': {'numero': 'F-0100', 'fecha': '27/10/2026', 'total': 100.0, 'tienda': 'GHM Maturín'},
      'requiere_fotos': fotos,
      'url': 'https://sistema.grupohmvenezuela.com/return-requests/31',
    };

/// Un teléfono alto: la hoja entera cabe sin desplazarse.
void telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('el inicio pinta las devoluciones aparte y la lista abre en la pestaña donde le toca algo', (tester) async {
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicioJson());
      return respuestaJson(listaJson());
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Devoluciones'), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'las abiertas: por verificar, por aprobar y por procesar');
    expect(find.text('Te tocan 2'), findsOneWidget);
    expect(find.textContaining('Las devoluciones de los clientes'), findsOneWidget, reason: 'sin pasos del pedido');

    await tester.tap(find.text('Devoluciones'));
    await tester.pumpAndSettle();
    final datos = pedidas.lastWhere((r) => r.url.path.endsWith('/mi-panel/proceso/devoluciones/datos')).url.queryParameters;
    expect(datos['vista'], 'aprobar', reason: 'la primera pestaña donde le toca algo');
    expect(datos['periodo'], 'todo');
    expect(datos['desde'], '0');
    expect(find.text('Por aprobar · 2'), findsOneWidget);
    expect(find.text('Hechas · 6'), findsOneWidget);
    expect(find.text('Devolución #31'), findsOneWidget);
    expect(find.text(usd(20)), findsOneWidget);
    expect(find.text('Contado'), findsOneWidget);
    expect(find.text('🧾 F-0100'), findsOneWidget);
    expect(find.text('🏬 GHM Maturín'), findsOneWidget);
    expect(find.text('«Llegó con la caja rota»'), findsOneWidget);
    expect(find.text('Pidió Ana Pérez · Hoy · Pendiente'), findsOneWidget);
    expect(find.text('Revisar y aprobar'), findsOneWidget);

    await tester.tap(find.text('Por verificar · 1'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters['vista'], 'verificar');
  });

  testWidgets('la hoja abre con lo que se devuelve y aprobar manda la nota', (tester) async {
    telefonoAlto(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') return respuestaJson({'success': 1, 'msg': 'Solicitud ahora en estado: Aprobada.'});
      if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/31')) return respuestaJson(detalleJson());
      return respuestaJson(listaJson());
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoDevolucionesPantalla(api: api, dev: devJson(), inicio: inicioJson())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y aprobar'));
    await tester.pumpAndSettle();

    expect(find.text('Aprobar devolución · #31'), findsOneWidget);
    expect(find.text('📝 Motivo de la devolución'), findsOneWidget);
    expect(find.text('Llegó con la caja rota'), findsOneWidget, reason: 'en la hoja, el motivo entero');
    expect(find.text('Aceite 20W50'), findsOneWidget);
    expect(find.text('Total de la factura'), findsOneWidget);
    expect(find.text('Lo que ha pasado'), findsOneWidget);
    expect(find.text('Abrir en el sistema'), findsOneWidget);
    expect(find.text('📷 Foto de la mercancía'), findsNothing, reason: 'contado no lleva foto');
    expect(find.text('Rechazar'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Nota de la aprobación (opcional)'), 'Todo en orden');
    await tester.tap(find.text('✓ Aprobar'));
    await tester.pumpAndSettle();

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/mi-panel/proceso/devoluciones/31/aprobar'));
    expect(envio.bodyFields['nota'], 'Todo en orden');
    expect(find.text('Solicitud ahora en estado: Aprobada.'), findsOneWidget);
    expect(pedidas.where((r) => r.url.path.endsWith('/proceso/devoluciones/datos')).length, 2, reason: 'de vuelta a la lista, se pone al día');
  });

  testWidgets('rechazar pide el motivo y lo manda como nota', (tester) async {
    telefonoAlto(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') return respuestaJson({'success': 1, 'msg': 'Solicitud rechazada.'});
      if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/31')) return respuestaJson(detalleJson());
      return respuestaJson(listaJson());
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoDevolucionesPantalla(api: api, dev: devJson(), inicio: inicioJson())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y aprobar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final confirmar = find.widgetWithText(FilledButton, 'Confirmar rechazo');
    expect(tester.widget<FilledButton>(confirmar).onPressed, isNull, reason: 'sin motivo no se puede rechazar');
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Factura vencida');
    await tester.pump();
    await tester.tap(confirmar);
    await tester.pumpAndSettle();

    final envio = pedidas.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/mi-panel/proceso/devoluciones/31/rechazar'));
    expect(envio.bodyFields['nota'], 'Factura vencida');
    expect(find.text('Solicitud rechazada.'), findsOneWidget);
  });

  testWidgets('en crédito sin aprobar, verificar y rechazar piden la foto de la mercancía', (tester) async {
    telefonoAlto(tester);
    final pedidas = <http.Request>[];
    const acciones = ['verificar', 'rechazar'];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.method == 'POST') return respuestaJson({'success': 1, 'msg': 'Listo.'});
      if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/31')) return respuestaJson(detalleJson(tipo: 'credito', acciones: acciones, fotos: true));
      return respuestaJson(listaJson(fila: filaJson(tipo: 'credito', acciones: acciones)));
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoDevolucionesPantalla(api: api, dev: devJson(), inicio: inicioJson())));
    await tester.pumpAndSettle();
    expect(find.text('Crédito'), findsOneWidget);
    await tester.tap(find.text('📦 Verificar la mercancía'));
    await tester.pumpAndSettle();

    expect(find.text('Verificar la mercancía · #31'), findsOneWidget);
    expect(find.text('📷 Foto de la mercancía'), findsOneWidget);
    expect(find.text('obligatoria · hasta 5'), findsOneWidget, reason: 'las que caben, del inicio');

    await tester.tap(find.text('✓ Mercancía verificada'));
    await tester.pumpAndSettle();
    expect(find.text('Falta la foto de la mercancía: es obligatoria.'), findsOneWidget);

    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing, reason: 'sin la foto ni siquiera pide el motivo');
    expect(find.text('Falta la foto de la mercancía: es obligatoria.'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
  });
}
