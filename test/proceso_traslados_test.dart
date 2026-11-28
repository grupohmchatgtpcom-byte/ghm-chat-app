import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/armar_ruta.dart';
import 'package:chat_ghm/pantallas/mi_ruta.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_traslado.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/traslado_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Las transferencias de stock en el Proceso de facturación y su ficha en el chat (app 0.9.44, 19 nov 2026, contrato de
// «sistema normal»): `App\Traslados\EnElProceso` (la fila y el detalle), `ProcesoFacturacionController::traslado` (las
// acciones) y `AvisoTraslado::ficha` (la ficha). Lo de los pedidos no cambia.

/// Un paso del inicio (`MiPanelAppController::procesoInicio`), con sus vistas en lista.
Map<String, dynamic> pasoJson(String clave, String titulo, List<(String, String, bool)> vistas, {String ayuda = ''}) => {
      'clave': clave,
      'titulo': titulo,
      'ico': '📝',
      'fondo': '#ede9fe',
      'tono': '#6d28d9',
      'ayuda': ayuda,
      'vistas': [for (final (c, n, hecho) in vistas) {'clave': c, 'nombre': n, 'hecho': hecho, 'todos': false}],
    };

/// El inicio de quien ve transferencias: `traslados` en true (a una app de antes, false).
Map<String, dynamic> inicioJson({bool traslados = true}) => {
      'ok': true,
      'pasos': [
        pasoJson('solicitados', 'Solicitados', [('por_aprobar', 'Por aprobar', false), if (traslados) ('rechazadas', 'Rechazadas', false)],
            ayuda: traslados ? 'Pedidos y transferencias que esperan aprobación' : 'Pedidos que esperan aprobación'),
        pasoJson('verificacion', 'Verificación', [('por_verificar', 'Por verificar', false), ('por_asignar', 'Por asignar', false), ('verificados', 'Verificados', true)],
            ayuda: 'Logística revisa y arma la ruta'),
      ],
      'conteos': {
        'solicitados': {'por_aprobar': 2, 'rechazadas': 1},
        'verificacion': {'por_verificar': 1, 'por_asignar': 0, 'verificados': 3},
      },
      'devoluciones': null,
      'conv_propia': 40,
      'dias_hechos': 45,
      'max_fotos': 10,
      'max_predespacho': 10,
      'mis_rutas': [],
      'rutas_panel': null,
      'periodos': [
        {'clave': 'todo', 'nombre': 'Todos'},
        {'clave': 'hoy', 'nombre': 'Hoy'},
      ],
      'traslados': traslados,
    };

/// Una fila de `EnElProceso::lista`: las MISMAS claves que un pedido, con `clase` y su bloque `traslado`.
Map<String, dynamic> filaTraslado({
  int id = 44,
  String estado = 'solicitud',
  String label = 'Por autorizar (Dirección)',
  List<String> acciones = const ['autorizar_traslado'],
  Map<String, dynamic>? rechazo,
  Map<String, dynamic>? devuelto,
  String? facturaUrl,
}) =>
    {
      'clase': 'traslado',
      'estado': estado,
      'estado_label': label,
      'paso': 0,
      'paso_v2': 0,
      'denegado': false,
      'id': id,
      'folio': 'TR2026/0044',
      'cliente': 'Galpón R. L. → Lubricantes El Mayor',
      'vendedor': 'Ana Pérez',
      'total': 312.5,
      'fecha': '2026-11-19',
      'hace': 'Hoy',
      'tipo': null,
      'mora': false,
      'devuelto': devuelto,
      'factura': facturaUrl == null ? null : 'TR2026/0044',
      'factura_url': facturaUrl,
      'devolucion_url': null,
      'chofer': null,
      'entregado': null,
      'oficina': false,
      'credito_oficina': false,
      'por_direccion': estado == 'solicitud' && rechazo == null,
      'direccion': null,
      'mapa': null,
      'fotos': <String, dynamic>{},
      'ruta': null,
      'traslado': {
        'origen': 'Galpón R. L.',
        'destino': 'Lubricantes El Mayor',
        'lineas': 2,
        'rechazo': rechazo,
        'ver_url': '/stock-transfers/$id',
      },
      'acciones': acciones,
    };

/// Una fila de pedido de siempre, para ver que conviven.
Map<String, dynamic> filaPedido() => {
      'id': 900,
      'folio': '2026/0900',
      'cliente': 'Ferretería El Tornillo',
      'vendedor': 'Luis Gómez',
      'total': 100.0,
      'hace': 'Ayer',
      'estado': 'pending_auth',
      'estado_label': 'Por autorizar',
      'acciones': ['autorizar'],
      'fotos': <String, dynamic>{},
    };

/// `mi-panel/proceso/datos`.
Map<String, dynamic> datosJson(List<Map<String, dynamic>> filas) => {
      'success': true,
      'pedidos': filas,
      'desde': 0,
      'hay_mas': false,
      'conteos': inicioJson()['conteos'],
      'conteos_vista': null,
      'rutas_abiertas': 0,
    };

/// `mi-panel/proceso/{id}` de una transferencia (`EnElProceso::detalle`).
Map<String, dynamic> detalleJson({Map<String, bool> puede = const {'autorizar': true, 'rechazar': true}, int faltan = 0, Map<String, dynamic>? rechazo, String? facturaUrl}) => {
      'success': true,
      'clase': 'traslado',
      'folio': 'TR2026/0044',
      'estado': 'solicitud',
      'estado_label': 'Por autorizar (Dirección)',
      'origen': {'id': 18, 'nombre': 'Galpón R. L.', 'como': 'Cuenta por bulto'},
      'destino': {'id': 11, 'nombre': 'Lubricantes El Mayor', 'como': 'Cuenta en unidades'},
      'solicitante': 'Ana Pérez',
      'pedido': 'Hoy 9:12 am',
      'nota': 'Para el fin de semana',
      'lineas': [
        {
          'id': 501,
          'producto': 'ACEITE 20W50 MOGULLF (920ml)',
          'sku': 'AC-20',
          'imagen': null,
          'cantidad': '2',
          'unidad': 'bultos de 1x12',
          'tipo': 'Bultos',
          'entrada': '24 unidades',
          'precio': 54.0,
          'subtotal': 108.0,
          'hay': '10 bultos',
          'alcanza': true,
          'apartado': false,
          'ok': false,
          'nota': '',
        },
        {
          'id': 502,
          'producto': 'FILTRO WIX 51515',
          'sku': 'WIX-51515',
          'imagen': null,
          'cantidad': '5',
          'unidad': 'sueltas de 1x6',
          'tipo': 'Sueltas',
          'entrada': '5 unidades',
          'precio': 9.0,
          'subtotal': 45.0,
          'hay': '3 sueltas',
          'alcanza': faltan == 0,
          'apartado': false,
          'ok': false,
          'nota': '',
        },
      ],
      'faltan': faltan,
      'total': 312.5,
      'rechazo': rechazo,
      'devuelto': null,
      'fotos': <String, dynamic>{},
      'historial': [
        {'label': 'Solicitado', 'quien': 'Ana Pérez', 'cuando': 'Hoy 9:12 am', 'notas': ''},
      ],
      'puede': {
        'autorizar': false,
        'rechazar': false,
        'reenviar': false,
        'facturar': false,
        'apartar': false,
        'verificar': false,
        ...puede,
      },
      'factura_url': facturaUrl,
      'ver_url': '/stock-transfers/44',
      'editar_url': null,
    };

/// Un teléfono alto: la hoja entera cabe sin desplazarse.
void telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

/// La hoja de una transferencia encima de algo, para que al terminar vuelva.
Future<void> abrirHoja(WidgetTester tester, Api api, PasoTraslado paso, {VoidCallback? alAprobarSalida}) async {
  // Con su Scaffold: el aviso del servidor sale en la pantalla de debajo al volver.
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
      builder: (c) => TextButton(
        onPressed: () => Navigator.of(c).push(MaterialPageRoute(
          builder: (_) => TrasladoPasoPantalla(api: api, paso: paso, id: 44, folio: 'TR2026/0044', alAprobarSalida: alAprobarSalida),
        )),
        child: const Text('abrir'),
      ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

Future<void> tocarTexto(WidgetTester tester, String texto) async {
  final b = find.text(texto);
  await tester.ensureVisible(b.first);
  await tester.pumpAndSettle();
  await tester.tap(b.first);
  await tester.pumpAndSettle();
}

/// Los campos de un POST de formulario.
Map<String, String> campos(http.Request r) => Uri.splitQueryString(r.body);

void main() {
  testWidgets('la lista junta pedidos y transferencias, con el filtro Todo / Pedidos / Transferencias en `clase`', (tester) async {
    telefonoAlto(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicioJson());
      final clase = r.url.queryParameters['clase'];
      return respuestaJson(datosJson([if (clase != 'pedidos') filaTraslado(), if (clase != 'traslados') filaPedido()]));
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Pedidos y transferencias que esperan aprobación'), findsOneWidget, reason: 'la ayuda del paso la da el servidor');

    await tester.tap(find.text('Solicitados'));
    await tester.pumpAndSettle();
    var datos = pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters;
    expect(datos['clase'], 'todos', reason: 'por omisión, todo');
    expect(find.text('Rechazadas · 1'), findsOneWidget, reason: 'la pestaña de los traslados rechazados');
    expect(find.text('🔁 Transferencia'), findsOneWidget);
    expect(find.text('Galpón R. L.'), findsOneWidget);
    expect(find.text('Lubricantes El Mayor'), findsOneWidget);
    expect(find.textContaining('Pidió Ana Pérez'), findsOneWidget);
    expect(find.textContaining('2 productos'), findsOneWidget);
    expect(find.text('Revisar y autorizar'), findsOneWidget, reason: 'el botón de su paso');
    expect(find.text('0 al cliente'), findsNothing, reason: 'un traslado nunca se pinta como POP ni comodato');
    expect(find.text('Ferretería El Tornillo'), findsOneWidget, reason: 'los pedidos siguen ahí');

    await tester.tap(find.byKey(const ValueKey('proceso_clase_traslados')));
    await tester.pumpAndSettle();
    datos = pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters;
    expect(datos['clase'], 'traslados');
    expect(find.text('Ferretería El Tornillo'), findsNothing);
    expect(find.byKey(const ValueKey('proceso_traslado_44')), findsOneWidget);
    final buscador = tester.widget<TextField>(find.byType(TextField));
    expect(buscador.decoration?.hintText, 'Buscar por número, tienda o producto');

    await tester.tap(find.byKey(const ValueKey('proceso_clase_pedidos')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters['clase'], 'pedidos');
    expect(find.byKey(const ValueKey('proceso_traslado_44')), findsNothing);

    // Vuelve a «Todo», que se recuerda mientras se navega: las pruebas de abajo empiezan como la app al abrir.
    await tester.tap(find.byKey(const ValueKey('proceso_clase_todos')));
    await tester.pumpAndSettle();
  });

  testWidgets('a quien no ve transferencias, ni el filtro ni `clase`', (tester) async {
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicioJson(traslados: false));
      return respuestaJson(datosJson([filaPedido()]));
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solicitados'));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters.containsKey('clase'), isFalse);
    expect(find.byKey(const ValueKey('proceso_clase_traslados')), findsNothing);
    expect(find.text('Ver más'), findsNothing);
  });

  testWidgets('la fila: rechazada con su motivo, devuelta por logística y «Lo hace…» cuando no le toca a quien mira', (tester) async {
    telefonoAlto(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicioJson());
      return respuestaJson(datosJson([
        filaTraslado(
          id: 45,
          label: 'Rechazada por Dirección',
          acciones: ['reenviar_traslado'],
          rechazo: {'quien': 'Marcos Salazar', 'cuando': 'Hoy 10:20 am', 'motivo': 'Falta el precio P1 del filtro'},
        ),
        filaTraslado(id: 46, estado: 'facturacion', label: 'Facturado · por preparar', acciones: [], facturaUrl: '/formatos/traslado/46/pdf'),
        filaTraslado(
          id: 47,
          estado: 'facturacion',
          label: 'Facturado · por preparar',
          acciones: ['apartar_traslado'],
          devuelto: {'quien': 'Pedro Rojas', 'cuando': 'Hoy 11:02 am', 'notas': 'Faltan 2 filtros', 'diferencias': 'FILTRO WIX 51515'},
        ),
      ]));
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solicitados'));
    await tester.pumpAndSettle();
    expect(find.text('✕ Rechazada · Marcos Salazar · Hoy 10:20 am'), findsOneWidget);
    expect(find.text('Falta el precio P1 del filtro'), findsOneWidget);
    expect(find.text('Ver el rechazo y reenviar'), findsOneWidget);
    expect(find.text('Lo hace el almacén.'), findsOneWidget, reason: 'sin acción para quien mira');
    expect(find.byKey(const ValueKey('proceso_traslado_factura_46')), findsOneWidget, reason: 'facturado: se ve su factura');
    expect(find.byKey(const ValueKey('proceso_traslado_factura_45')), findsNothing, reason: 'sin facturar no hay factura');
    expect(find.textContaining('↩ Devuelto por logística · Pedro Rojas'), findsOneWidget);
    expect(find.text('No cuadra: FILTRO WIX 51515'), findsOneWidget);
    expect(find.text('📦 Volver a preparar'), findsOneWidget);
    expect(find.text('Detalle'), findsNWidgets(3), reason: 'cada transferencia se puede ver entera');
  });

  testWidgets('autorizar: el boleto, lo que hay en el origen, y autorizar va a su puerta', (tester) async {
    telefonoAlto(tester);
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': true, 'msg': 'Traslado TR2026/0044 autorizado y facturado: sale de Galpón R. L. y queda en tránsito.'});
      }
      return respuestaJson(detalleJson());
    }));
    await abrirHoja(tester, api, PasoTraslado.autorizar);
    expect(find.byKey(const ValueKey('tr_boleto')), findsOneWidget);
    expect(find.text('Sale de'), findsOneWidget);
    expect(find.text('Llega a'), findsOneWidget);
    expect(find.text('Cuenta por bulto'), findsOneWidget);
    expect(find.text('Valor al P1'), findsOneWidget);
    expect(find.text('\$312,50'), findsOneWidget);
    expect(find.text('Para el fin de semana'), findsOneWidget, reason: 'la nota de la solicitud');
    expect(find.text('Hay en Galpón R. L.: 10 bultos'), findsOneWidget);
    expect(find.text('entran 24 unidades'), findsOneWidget, reason: 'lo que entra en el destino, en unidades');
    expect(find.text('\$54,00 c/u al P1'), findsOneWidget);
    expect(find.textContaining('Al autorizar se factura sola'), findsOneWidget);

    await tocarTexto(tester, '✓ Autorizar y facturar');
    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/autorizar'));
    expect(find.textContaining('autorizado y facturado'), findsOneWidget, reason: 'el aviso del servidor');
    expect(find.text('abrir'), findsOneWidget, reason: 'hecho, vuelve a la lista');
  });

  testWidgets('autorizar con lo que no alcanza: el botón se apaga y rechazar pide el motivo', (tester) async {
    telefonoAlto(tester);
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': true, 'msg': 'Traslado TR2026/0044 rechazado: vuelve a quien lo pidió con tu motivo.'});
      }
      return respuestaJson(detalleJson(faltan: 1));
    }));
    await abrirHoja(tester, api, PasoTraslado.autorizar);
    expect(find.text('No alcanza el stock en Galpón R. L.'), findsOneWidget);
    expect(find.text('⚠ No alcanza: en Galpón R. L. hay 3 sueltas'), findsOneWidget);
    final autorizar = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '✓ Autorizar y facturar'));
    expect(autorizar.onPressed, isNull, reason: 'lo que no alcanza se corrige o se rechaza');

    await tocarTexto(tester, 'Rechazar');
    expect(enviados, isEmpty, reason: 'el primer toque abre el motivo');
    expect(find.text('Confirmar rechazo'), findsOneWidget);
    await tocarTexto(tester, 'Confirmar rechazo');
    expect(enviados, isEmpty, reason: 'sin motivo no se rechaza');
    expect(find.textContaining('Escribe el motivo del rechazo'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Motivo del rechazo · vuelve a quien la pidió *'), 'No hay filtros en el Galpón');
    await tocarTexto(tester, 'Confirmar rechazo');
    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/rechazar'));
    expect(campos(enviados.single)['motivo'], 'No hay filtros en el Galpón');
  });

  testWidgets('la rechazada: su motivo y «Enviar otra vez»', (tester) async {
    telefonoAlto(tester);
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': true, 'msg': 'Traslado TR2026/0044 enviado otra vez a Dirección.'});
      }
      return respuestaJson(detalleJson(puede: {'reenviar': true}, rechazo: {'quien': 'Marcos Salazar', 'cuando': 'Hoy 10:20 am', 'motivo': 'Sin precio P1'}));
    }));
    await abrirHoja(tester, api, PasoTraslado.reenviar);
    expect(find.text('✕ Rechazada por Marcos Salazar · Hoy 10:20 am'), findsOneWidget);
    expect(find.text('Sin precio P1'), findsOneWidget);
    await tocarTexto(tester, 'Enviar otra vez');
    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/reenviar'));
  });

  testWidgets('si ya cambió de paso, la hoja solo se ve', (tester) async {
    telefonoAlto(tester);
    final api = Api(cliente: MockClient((r) async => respuestaJson(detalleJson(puede: {}))));
    await abrirHoja(tester, api, PasoTraslado.autorizar);
    expect(find.text('Ya cambió de paso'), findsOneWidget);
    expect(find.text('✓ Autorizar y facturar'), findsNothing);
    expect(find.text('Rechazar'), findsNothing);
  });

  testWidgets('el historial va del primer paso al último, como llega', (tester) async {
    telefonoAlto(tester);
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          ...detalleJson(puede: {}),
          'historial': [
            {'label': 'Solicitado', 'quien': 'Ana Pérez', 'cuando': 'Hoy 9:12 am', 'notas': ''},
            {'label': 'Autorizado y facturado', 'quien': 'Marcos Dirección', 'cuando': 'Hoy 9:40 am', 'notas': ''},
          ],
        })));
    await abrirHoja(tester, api, PasoTraslado.ver);
    final ultimo = find.text('Autorizado y facturado · Marcos Dirección');
    await tester.scrollUntilVisible(ultimo, 200, scrollable: find.byType(Scrollable).first);
    expect(tester.getTopLeft(find.text('Solicitado · Ana Pérez')).dy, lessThan(tester.getTopLeft(ultimo).dy));
  });

  testWidgets('predespacho: marcar, guardar el avance y confirmar exige la factura del traslado', (tester) async {
    telefonoAlto(tester);
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': true, 'msg': 'Avance guardado: faltan 1 producto(s) por apartar.'});
      }
      return respuestaJson(detalleJson(puede: {'apartar': true}, facturaUrl: '/formatos/traslado/44/pdf'));
    }));
    await abrirHoja(tester, api, PasoTraslado.apartar);
    expect(find.text('0 de 2'), findsOneWidget);
    expect(find.text('🧾 Foto de la factura del traslado'), findsOneWidget);
    expect(find.byKey(const ValueKey('tr_imprimir_factura')), findsOneWidget, reason: 'facturado: se imprime desde aquí');

    await tocarTexto(tester, 'Marcar todo');
    expect(find.text('2 de 2'), findsOneWidget);

    await tocarTexto(tester, 'Guardar avance');
    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/apartar'));
    final c = campos(enviados.single);
    expect(c['confirmar'], '0');
    expect(jsonDecode(c['lineas']!), {
      '501': {'apartado': 1},
      '502': {'apartado': 1},
    });
    expect(find.text('abrir'), findsNothing, reason: 'el avance no cierra la hoja');

    await tocarTexto(tester, '✓ Confirmar');
    expect(find.text('Falta la foto de la factura del traslado: es obligatoria.'), findsOneWidget);
    expect(enviados, hasLength(1), reason: 'sin las fotos no se confirma');
  });

  testWidgets('verificar: aprobar la salida va a su puerta y sigue con la ruta; devolver pide la observación', (tester) async {
    telefonoAlto(tester);
    final enviados = <http.Request>[];
    var siguio = false;
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': true, 'msg': 'Salida aprobada. El traslado está listo para la ruta.'});
      }
      return respuestaJson(detalleJson(puede: {'verificar': true}));
    }));
    await abrirHoja(tester, api, PasoTraslado.verificar, alAprobarSalida: () => siguio = true);
    await tocarTexto(tester, '↩ Devolver al almacén');
    expect(find.text('Escribe la observación para el almacén.'), findsOneWidget);
    expect(enviados, isEmpty);

    await tocarTexto(tester, '✓ Aprobar salida');
    expect(enviados, isEmpty, reason: 'falta marcar lo que está correcto');
    await tocarTexto(tester, 'Marcar todo');
    await tocarTexto(tester, '✓ Aprobar salida');
    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/verificar'));
    expect(campos(enviados.single)['decision'], 'aprobar');
    expect(siguio, isTrue, reason: 'aprobada la salida, se arma su ruta');
  });

  testWidgets('Armar ruta de una transferencia habla de la tienda, no del cliente', (tester) async {
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          'success': 1,
          'pedido': {'id': 44, 'folio': 'TR2026/0044'},
          'pop': false,
          'entrega': {'guardada': 'Lubricantes El Mayor, Av. Bolívar, Maturín', 'mapa': null, 'buscar': 'https://www.google.com/maps', 'visita': null, 'tienda': 'Lubricantes El Mayor'},
          'gente': [
            {'id': 77, 'nombre': 'Luis Gómez', 'chofer': true, 'foto': null, 'vehiculo': null, 'rutas': []},
          ],
        })));
    await tester.pumpWidget(MaterialApp(home: ArmarRutaPantalla(api: api, pedidoId: 44, folio: 'TR2026/0044', recienVerificado: true)));
    await tester.pumpAndSettle();
    expect(find.text('✓ Transferencia verificada'), findsOneWidget);
    expect(find.text('La tienda destino · sin punto en el mapa'), findsOneWidget, reason: 'su dirección escrita: la parada irá sin mapa');
    expect(find.text('¿Quién la lleva?'), findsOneWidget);
    expect(find.text('Guardada del cliente'), findsNothing);
  });

  test('la parada de una transferencia: su número y la factura firmada por la tienda', () {
    final t = {'traslado': true, 'folio': 'TR2026/0044', 'factura': 'TR2026/0044', 'tipo': ''};
    expect(paradaDeTraslado(t), isTrue);
    expect(numeroDeParada(t), '🔁 Transferencia TR2026/0044');
    expect(numeroDeParada({'folio': '#900', 'factura': '128001'}), 'Factura 128001', reason: 'un pedido, como siempre');
    expect(paradaDeTraslado({'tipo': 'pop'}), isFalse);
  });

  test('la factura del traslado se pide con el token, y un servidor de antes lo dice', () {
    expect(urlFacturaTraslado(44), '$apiBase/formatos/traslado/44/pdf');
    expect(errorDeFacturaTraslado(ApiError(404, 'Not Found')), 'La factura del traslado todavía no se puede abrir desde la app.');
    expect(errorDeFacturaTraslado(ApiError(403, 'Unauthorized action.')), 'No tienes permiso para ver la factura de este traslado.');
    expect(errorDeFacturaTraslado(ApiError(0, 'Sin conexión', 'red')), 'Sin conexión: la factura no se pudo bajar.');
  });

  group('la ficha del chat', () {
    Map<String, dynamic> snap({String evento = 'rechazado', bool alerta = true}) => {
          'formato': 'traslado',
          'evento': evento,
          'evento_label': 'Rechazada por Dirección',
          'titulo': 'Transferencia rechazada',
          'emoji': '⛔',
          'color': '#b91c1c',
          'id': 44,
          'folio': 'TR2026/0044',
          'origen': 'Galpón R. L.',
          'destino': 'Lubricantes El Mayor',
          'solicitante': 'Ana Pérez',
          'solicitado': '19/11/2026 9:12 am',
          'estado': 'solicitud',
          'estado_label': 'Rechazada por Dirección',
          'pasos': ['Solicitada', 'Autorizada', 'Preparada', 'Verificada', 'En camino', 'Entregada'],
          'paso': 0,
          'alerta': alerta,
          'sigue': 'Sigue: quien la pidió la corrige y la envía otra vez',
          'lineas': 5,
          'productos': [
            {'producto': 'ACEITE 20W50 MOGULLF (920ml)', 'cantidad': '2', 'unidad': 'bultos de 1x12'},
            {'producto': 'FILTRO WIX 51515', 'cantidad': '5', 'unidad': 'sueltas de 1x6'},
          ],
          'mas': 3,
          'total': '\$ 312,50',
          'motivo': 'Falta el precio P1 del filtro',
          'chofer': '',
          'nota': '',
          'fotos': [],
          'quien': 'Marcos Salazar',
          'cuando': '19/11/2026 10:20 am',
          'proceso': '/chat/mi-panel/proceso?paso=solicitados&vista=rechazadas&clase=traslados&buscar=TR2026%2F0044',
          'factura_url': '',
          'link': '/stock-transfers/44',
        };
    FichaAccion ficha(Map<String, dynamic> s) => FichaAccion(clave: 'traslado.rechazado', entidadTipo: 'traslado', entidadId: 44, snapshot: s);

    test('es su tipo (no un trámite) y su hilo es el del traslado', () {
      expect(tipoDeFicha(ficha(snap())), TipoFicha.traslado);
      final c = comentariosDe(ficha(snap()));
      expect(c?.tipo, 'traslado');
      expect(c?.id, 44);
      expect(c?.titulo, 'Transferencia TR2026/0044 · Galpón R. L. → Lubricantes El Mayor');
    });

    test('el enlace del Proceso se lee en sus partes', () {
      final e = enlaceDelProceso(snap()['proceso'] as String);
      expect(e?.paso, 'solicitados');
      expect(e?.vista, 'rechazadas');
      expect(e?.clase, 'traslados');
      expect(e?.buscar, 'TR2026/0044');
      expect(enlaceDelProceso('/stock-transfers/44'), isNull);
    });

    testWidgets('el boleto: de dónde a dónde, el paso, lo que sigue, el motivo y los productos', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: TarjetaFicha(ficha: ficha(snap()), contexto: ContextoFicha(api: Api()))))),
      ));
      await tester.pump();
      expect(find.text('🔁 Transferencia'), findsOneWidget);
      expect(find.text('Transferencia rechazada'), findsOneWidget);
      expect(find.text('Galpón R. L.'), findsOneWidget);
      expect(find.text('Lubricantes El Mayor'), findsOneWidget);
      expect(find.text('1 de 6'), findsOneWidget);
      expect(find.text('Sigue: quien la pidió la corrige y la envía otra vez'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_traslado_motivo')), findsOneWidget);
      expect(find.textContaining('Falta el precio P1 del filtro'), findsOneWidget);
      expect(find.text('2 bultos de 1x12'), findsOneWidget);
      expect(find.text('y 3 productos más'), findsOneWidget);
      expect(find.text('\$ 312,50'), findsOneWidget);
      expect(find.text('Factura PDF'), findsNothing, reason: 'sin facturar no hay factura');
      expect(find.text('Abrir en el Proceso'), findsOneWidget);
    });

    testWidgets('«Abrir en el Proceso» entra al paso con su pestaña, el filtro y su número buscado', (tester) async {
      telefonoAlto(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicioJson());
        return respuestaJson(datosJson([filaTraslado(id: 44, acciones: ['reenviar_traslado'])]));
      }));
      final s = {...snap(), 'factura_url': '/formatos/traslado/44/pdf'};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: TarjetaFicha(ficha: ficha(s), contexto: ContextoFicha(api: api))))),
      ));
      await tester.pump();
      expect(find.text('Factura PDF'), findsOneWidget, reason: 'facturada: su PDF');
      await tester.tap(find.text('Abrir en el Proceso'));
      await tester.pumpAndSettle();
      final datos = pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters;
      expect(datos['paso'], 'solicitados');
      expect(datos['vista'], 'rechazadas');
      expect(datos['clase'], 'traslados');
      expect(datos['buscar'], 'TR2026/0044');
      expect(find.byKey(const ValueKey('proceso_traslado_44')), findsOneWidget);
    });
  });
}
