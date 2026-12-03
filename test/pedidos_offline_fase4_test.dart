import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/api/catalogo_offline.dart';
import 'package:chat_ghm/api/hora_servidor.dart';
import 'package:chat_ghm/api/pos_offline.dart';
import 'package:chat_ghm/api/visitas_offline.dart';
import 'package:chat_ghm/asistencia/reloj_servidor.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/estado/visita_estado.dart';
import 'package:chat_ghm/pantallas/mis_clientes.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/pantallas/visita_nueva.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

void _pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _darVueltas(WidgetTester tester, bool Function() listo, {int max = 160}) async {
  for (var i = 0; i < max && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

Future<void> _tocar(WidgetTester tester, Finder f, {bool esperar = true}) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  if (esperar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _sembrarCatalogo(Api api, {required int uid}) async {
  await CatalogoOffline.instancia.descargarAlmacen(
    api,
    usuarioId: uid,
    locationId: 19,
    incluirFotos: false,
  );
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pedidos_off_f4_');
    HoraServidor.reiniciar();
    CatalogoOffline.olvidarCarpeta();
    VisitasOffline.reiniciarParaPruebas();
    ColaVisitasOffline.reiniciarParaPruebas();
    ColaPedidosOffline.reiniciarParaPruebas();
    CatalogoOffline.carpetaDePrueba = Directory('${tmp.path}/catalogo_offline');
    VisitasOffline.carpetaDePrueba = Directory('${tmp.path}/visitas_offline');
    ColaPedidosOffline.carpetaDePrueba = Directory('${tmp.path}/pos_cola');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    HoraServidor.reiniciar();
    CatalogoOffline.carpetaDePrueba = null;
    CatalogoOffline.olvidarCarpeta();
    VisitasOffline.reiniciarParaPruebas();
    ColaVisitasOffline.reiniciarParaPruebas();
    ColaPedidosOffline.reiniciarParaPruebas();
    Borrador.carpetaDePrueba = null;
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Api crearServidor({
    required bool Function() conRed,
    required List<String> ordenLlamadas,
    required List<Map<String, dynamic>> enviosPos,
    required List<String> enviosVisita,
  }) {
    return Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'location_id': 19,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'label_detal': 'Detal 1',
            'label_mayor': 'Mayor 1',
            'ubicaciones': [
              {
                'id': 19,
                'nombre': 'Almacén Caracas',
                'detal': [
                  {'k': 'pd1', 'n': 'Detal 1'},
                ],
                'mayor': [
                  {'k': 'pm1', 'n': 'Mayor 1'},
                ],
              },
            ],
            'categorias': [
              {'id': 5, 'nombre': 'Filtros'},
            ],
            'marcas': [
              {'id': 2, 'nombre': 'WIX'},
            ],
            'referencias': const [],
          });
        }
        if (p.endsWith('/catalogo/productos')) {
          final modo = r.url.queryParameters['modo'] ?? 'productos';
          if (modo == 'filtros') {
            return respuestaJson({'data': [], 'current_page': 1, 'last_page': 1, 'total': 0});
          }
          return respuestaJson({
            'data': [
              {
                'id': 501,
                'product_id': 88,
                'product_name': 'Filtro de Aceite WIX',
                'variation_name': '',
                'sub_sku': 'WIX-51515',
                'type': 'single',
                'stock': 12,
                'unidad': 'Und',
                'category_id': 5,
                'brand_id': 2,
                'price_detal': 15.0,
                'price_mayor': 12.0,
              },
              {
                'id': 502,
                'product_id': 89,
                'product_name': 'Bujía Iridium',
                'variation_name': '',
                'sub_sku': 'NGK-99',
                'type': 'single',
                'stock': 6,
                'unidad': 'Und',
                'category_id': 5,
                'brand_id': 2,
                'price_detal': 20.0,
                'price_mayor': 16.0,
              },
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 2,
          });
        }

        if (!conRed()) throw http.ClientException('Sin señal');

        if (p.endsWith('/arranque')) {
          return respuestaJson({
            'ok': true,
            'usuario': {'id': 3, 'nombre': 'Ana', 'usuario': 'ana'},
            'servidor': {'ahora': '2026-12-03T11:20:00-04:00'},
          });
        }
        if (p.endsWith('/ajax/conversaciones') || p.endsWith('/ajax/carpetas')) {
          return respuestaJson({'conversaciones': [], 'carpetas': []});
        }
        if (p.endsWith('/pos/guardar')) {
          ordenLlamadas.add('pos_guardar');
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          enviosPos.add(body);
          return respuestaJson({'success': true, 'msg': 'Pedido #9001 registrado.'});
        }
        if (p.endsWith('/rutas/evaluar/55') && r.method == 'POST') {
          ordenLlamadas.add('ruta_evaluar');
          enviosVisita.add(utf8.decode(r.bodyBytes, allowMalformed: true));
          return respuestaJson({'success': true, 'msg': 'Visita guardada.'});
        }
        if (p.endsWith('/rutas/chat/mis-pedidos')) {
          return respuestaJson({
            'success': true,
            'moneda': '\$',
            'conteos': {'en_curso': enviosPos.length, 'terminados': 0, 'todos': enviosPos.length},
            'items': [
              for (var i = 0; i < enviosPos.length; i++)
                {
                  'clase': 'pedido',
                  'id': 900 + i,
                  'icono': enviosPos[i]['tipo'] == 'cotizacion' ? '📄' : '🛒',
                  'folio': 'F-${900 + i}',
                  'monto': 15.0,
                  'cliente': 'Cliente demo',
                  'fecha': '2026-12-03',
                  'estado': 'Registrado',
                  'en_curso': true,
                  'pasos': [],
                },
            ],
          });
        }
        return respuestaJson({'success': false}, 404);
      }),
    )..token = 'tok';
  }

  testWidgets('Caso 1: armar y agendar un pedido 100 % sin señal desde catálogo y cartera offline', (tester) async {
    _pantallaGrande(tester);
    final local = AlmacenEnMemoria();
    var hayRed = true;
    final orden = <String>[];
    final enviosPos = <Map<String, dynamic>>[];

    final ahoraFijo = DateTime(2026, 12, 3, 11, 20, 0);
    HoraServidor.local = local;
    HoraServidor.reloj = () => ahoraFijo;
    HoraServidor.arranque = () async => (transcurrido: 10000, arranques: 1);
    HoraServidor.anclar('2026-12-03T11:20:00-04:00');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    final api = crearServidor(conRed: () => hayRed, ordenLlamadas: orden, enviosPos: enviosPos, enviosVisita: []);
    final app = AppEstado(api: api, almacen: AlmacenFalso('tok'), local: local);
    await tester.runAsync(() => app.iniciar());

    // Prepara catálogo (Fase 2) y cartera de clientes (Fase 3) antes de salir a calle sin nunca abrir POS.
    await tester.runAsync(() => _sembrarCatalogo(api, uid: 3));
    await tester.runAsync(() => VisitasOffline.instancia.guardarCartera(
          3,
          [
            {
              'id': 77,
              'nombre': 'Súper Mercado El Sol',
              'rif': 'J-999999',
              'mobile': '04141112233',
              'direccion': 'Av. Las Palmas',
              'vencido_monto': 0,
            },
          ],
          completa: true,
        ));

    // Corta internet completamente.
    hayRed = false;
    String? mensajeDevuelto;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    mensajeDevuelto = await abrirPedidoPos(ctx, api: api, conv: 40);
                  },
                  child: const Text('Abrir pedido'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await _tocar(tester, find.text('Abrir pedido'), esperar: false);
    await _darVueltas(tester, () => find.text('Filtro de Aceite WIX').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // Sintetizó inicio y cargó productos desde el catálogo offline.
    expect(find.text('Almacén Caracas'), findsOneWidget);
    expect(find.textContaining('Sin conexión'), findsAtLeastNWidgets(1));
    expect(find.text('Filtro de Aceite WIX'), findsOneWidget);

    // Busca otro producto localmente.
    await tester.enterText(find.widgetWithText(TextField, 'Buscar por nombre o código…'), 'bujia');
    await tester.pump(const Duration(milliseconds: 450));
    await _darVueltas(tester, () => find.text('Bujía Iridium').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Bujía Iridium'), findsOneWidget);

    // Elige cliente desde la cartera local de Fase 3.
    await _tocar(tester, find.text('Elegir el cliente'), esperar: false);
    await _darVueltas(tester, () => find.textContaining('Súper Mercado El Sol').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await _tocar(tester, find.textContaining('Súper Mercado El Sol').first);

    // Agrega Bujía Iridium (1 ud @ Detal 1 = $20,00).
    await _tocar(tester, find.byTooltip('Añadir').first);
    await _tocar(tester, find.text('Revisar y enviar'));

    // Verifica que aparece el banner de precios estimados y total estimado.
    expect(find.textContaining('precios y totales estimados'), findsOneWidget);
    expect(find.textContaining('20,00'), findsAtLeastNWidgets(1));

    // Cambia negociación offline a Crédito + BCV.
    await _tocar(tester, find.text('Crédito'));
    await _tocar(tester, find.text('BCV'));

    // Envía sin conexión -> acepta aviso «Pedido sin descuento».
    await _tocar(tester, find.text('Agendar pedido'));
    expect(find.text('Pedido sin descuento'), findsOneWidget);
    await _tocar(tester, find.text('Hacer pedido'), esperar: false);
    await _darVueltas(tester, () => mensajeDevuelto != null);

    expect(mensajeDevuelto, contains('Sin conexión'));
    expect(mensajeDevuelto, contains('11:20'));
    final enCola = ColaPedidosOffline.instancia.pendientesDe(3);
    expect(enCola.length, 1);
    expect(enCola.first.tipo, 'pedido');
    expect(enCola.first.clienteId, 77);
    expect(enCola.first.condicion, 'credito');
    expect(enCola.first.moneda, 'bcv');
    expect(enCola.first.totalEstimado, closeTo(20.0, 0.01));
    expect(enCola.first.payload['conv'], 40);
    expect(enCola.first.payload['clave_envio'], isNotEmpty);

    // El borrador quedó descartado al encolarse.
    final b = Borrador(local, clave: PosEstado.claveBorrador(3, 'pedido', 40));
    expect(await tester.runAsync(() => b.leer()), isNull);
  });

  testWidgets('Caso 2: cotización offline aparece en MisPedidosPantalla y se sube con «Subir ahora» al volver la señal', (tester) async {
    _pantallaGrande(tester);
    final local = AlmacenEnMemoria();
    var hayRed = true;
    final orden = <String>[];
    final enviosPos = <Map<String, dynamic>>[];

    final ahoraFijo = DateTime(2026, 12, 3, 12, 5, 0);
    HoraServidor.local = local;
    HoraServidor.reloj = () => ahoraFijo;
    HoraServidor.arranque = () async => (transcurrido: 20000, arranques: 1);
    HoraServidor.anclar('2026-12-03T12:05:00-04:00');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    final api = crearServidor(conRed: () => hayRed, ordenLlamadas: orden, enviosPos: enviosPos, enviosVisita: []);
    final app = AppEstado(api: api, almacen: AlmacenFalso('tok'), local: local);
    await tester.runAsync(() => app.iniciar());

    await tester.runAsync(() => _sembrarCatalogo(api, uid: 3));
    await tester.runAsync(() => VisitasOffline.instancia.guardarCartera(
          3,
          [
            {'id': 80, 'nombre': 'Auto Repuestos Norte', 'rif': 'J-888', 'mobile': '04140000000', 'direccion': 'Norte'},
          ],
          completa: true,
        ));

    hayRed = false;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton(
                    onPressed: () => abrirCotizacionPos(ctx, api: api, conv: 41),
                    child: const Text('Nueva cotización'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => MisPedidosPantalla(api: api, conv: 41))),
                    child: const Text('Ver mis pedidos'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await _tocar(tester, find.text('Nueva cotización'), esperar: false);
    await _darVueltas(tester, () => find.text('Filtro de Aceite WIX').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    await _tocar(tester, find.text('Elegir el cliente'), esperar: false);
    await _darVueltas(tester, () => find.textContaining('Auto Repuestos Norte').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await _tocar(tester, find.textContaining('Auto Repuestos Norte').first);
    await _tocar(tester, find.byTooltip('Añadir').first);
    await _tocar(tester, find.text('Revisar y enviar'));

    await _tocar(tester, find.text('Guardar cotización'), esperar: false);
    await _darVueltas(tester, () => find.text('Ver mis pedidos').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(ColaPedidosOffline.instancia.pendientesDe(3).first.tipo, 'cotizacion');

    // Abre MisPedidosPantalla todavía sin conexión.
    await _tocar(tester, find.text('Ver mis pedidos'), esperar: false);
    await _darVueltas(tester, () => find.textContaining('En cola sin señal').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.textContaining('Auto Repuestos Norte'), findsOneWidget);
    expect(find.text('Subir ahora'), findsOneWidget);

    // Regresa internet y el vendedor sube manualmente.
    hayRed = true;
    await _tocar(tester, find.text('Subir ahora'), esperar: false);
    await _darVueltas(tester, () => enviosPos.isNotEmpty && ColaPedidosOffline.instancia.pendientesDe(3).isEmpty);

    expect(enviosPos.single['tipo'], 'cotizacion');
    expect(enviosPos.single['contact_id'], 80);
    expect(enviosPos.single['conv'], 41);
    expect((enviosPos.single['lineas'] as List).length, 1);
  });

  testWidgets('Caso 3: desde VisitaPantalla offline monta pedido con cliente preseleccionado y sube ANTES que la visita', (tester) async {
    _pantallaGrande(tester);
    final local = AlmacenEnMemoria();
    var hayRed = true;
    final orden = <String>[];
    final enviosPos = <Map<String, dynamic>>[];
    final enviosVisita = <String>[];

    final ahoraFijo = DateTime(2026, 12, 3, 14, 15, 0);
    HoraServidor.local = local;
    HoraServidor.reloj = () => ahoraFijo;
    HoraServidor.arranque = () async => (transcurrido: 30000, arranques: 1);
    HoraServidor.anclar('2026-12-03T14:15:00-04:00');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    final foto = File('${tmp.path}/cache/visita.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_png);

    final api = crearServidor(conRed: () => hayRed, ordenLlamadas: orden, enviosPos: enviosPos, enviosVisita: enviosVisita);
    final app = AppEstado(api: api, almacen: AlmacenFalso('tok'), local: local);
    await tester.runAsync(() => app.iniciar());

    await tester.runAsync(() => _sembrarCatalogo(api, uid: 3));
    await tester.runAsync(() => VisitasOffline.instancia.aprenderDeDatos(3, 55, {
          'success': 1,
          'cliente': {
            'id': 55,
            'nombre': 'Bodega La Esquina',
            'ci': 'J-555',
            'mobile': '04145550000',
            'direccion': 'Av. Bolívar',
            'position': '9.7457,-63.1832',
            'tiene_ubicacion': true,
            'tiene_entrega': true,
          },
          'radio_metros': 500,
          'max_fotos': 4,
          'moneda': '\$',
          'parada_id': 301,
          'parada_ruta_id': 77,
          'plantilla': [
            {
              'nombre': 'Exhibición',
              'items': [
                {
                  'texto': '¿El cliente tiene factura vencida?',
                  'tipo': 'si_no',
                  'desplegar': true,
                  'desplegar_cuando': 'ambos',
                },
              ],
            },
          ],
          'facturas_vencidas': const [],
          'comprobantes': const [],
        }));

    hayRed = false;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: VisitaPantalla(
            api: api,
            cliente: 55,
            parada: 301,
            ruta: 77,
            conv: 42,
            leerGps: ({bool pedirPermiso = true}) async => const LecturaGps(estado: 'ok', lat: 9.7457, lon: -63.1832, precision: 8),
            tomarFoto: (_) async => foto.path,
            local: local,
            miId: 3,
            colaVisitas: ColaVisitasOffline.instancia,
            relojServidor: RelojServidor(local),
          ),
        ),
      ),
    );

    await _darVueltas(tester, () => find.text('Sí, estoy aquí').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // Paso 1: ubicación -> confirma que está en el sitio.
    await _tocar(tester, find.text('Sí, estoy aquí'));
    await _tocar(tester, find.text('Continuar ›'));

    // Paso 2: llegada -> inicia evaluación completa, pasa categoría y va a fotos.
    await _tocar(tester, find.text('Iniciar visita con evaluación'), esperar: false);
    await _darVueltas(tester, () => find.text('¿El cliente tiene factura vencida?').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await _tocar(tester, find.text('Siguiente ›'), esperar: false);
    await _darVueltas(tester, () => find.text('Foto 1').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // Paso fotos -> adjunta 1 foto y continúa hacia acciones.
    await _tocar(tester, find.text('Foto 1'));
    await _tocar(tester, find.text('Tomar foto'), esperar: false);
    await _darVueltas(tester, () => find.byType(Image).evaluate().isNotEmpty);
    await _tocar(tester, find.text('Siguiente ›'));

    // Paso acciones -> toca «Pedido o cotización» -> «Nuevo pedido en la app».
    await _tocar(tester, find.text('Pedido o cotización'));
    await _tocar(tester, find.text('Nuevo pedido en la app'), esperar: false);
    await _darVueltas(tester, () => find.text('Filtro de Aceite WIX').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // El cliente de la visita ya viene preseleccionado.
    expect(find.textContaining('Bodega La Esquina'), findsOneWidget);

    await _tocar(tester, find.byTooltip('Añadir').first);
    await _tocar(tester, find.text('Revisar y enviar'));
    await _tocar(tester, find.text('Agendar pedido'));
    await _tocar(tester, find.text('Hacer pedido'), esperar: false);
    await _darVueltas(tester, () => find.textContaining('Registrado en esta visita').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // El pedido en cola aparece enseguida como comprobante dentro de la visita.
    expect(find.textContaining('En cola'), findsAtLeastNWidgets(1));

    // Termina la visita offline en el paso de cierre.
    await _tocar(tester, find.text('Ir al cierre ›'));
    await _tocar(tester, find.text('📌 Otro'));
    await _tocar(tester, find.text('💾 Guardar visita'), esperar: false);
    await _darVueltas(tester, () => ColaVisitasOffline.instancia.pendientesDe(3).isNotEmpty);

    expect(ColaPedidosOffline.instancia.pendientesDe(3).length, 1);
    expect(ColaVisitasOffline.instancia.pendientesDe(3).length, 1);

    // Al volver internet, ChatsEstado.vaciarCola() sube PRIMERO /pos/guardar y DESPUÉS /rutas/evaluar/55.
    hayRed = true;
    final chats = ChatsEstado(api, local: local, miId: 3, observarCicloDeVida: false);
    addTearDown(chats.dispose);
    await tester.runAsync(() => chats.vaciarCola());

    expect(orden, ['pos_guardar', 'ruta_evaluar']);
    expect(enviosPos.single['contact_id'], 55);
    expect(enviosVisita.length, 1);
    expect(ColaPedidosOffline.instancia.pendientesDe(3), isEmpty);
    expect(ColaVisitasOffline.instancia.pendientesDe(3), isEmpty);
  });
}
