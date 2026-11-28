import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/conteo_herramienta.dart';
import 'package:chat_ghm/pantallas/conteo_panel.dart';
import 'package:chat_ghm/pantallas/ventas.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void _telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  group('Conteo específico (0.9.54)', () {
    test('ConteoContarEstado abre con especifico=1, guarda es_especifico: 1, ignora por_contar y persiste en borrador', () async {
      final pedidas = <http.Request>[];
      final local = AlmacenEnMemoria();
      final api = Api(
        cliente: MockClient((r) async {
          pedidas.add(r);
          final p = r.url.path;
          if (p.endsWith('/mi-panel/conteos/contar')) {
            return respuestaJson({
              'success': true,
              'ubicaciones': [
                {'id': 4, 'nombre': 'KIN-KIN MOTORS', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false},
              ],
              'grupos_ficha': ['Conteo de inventario'],
              'bloqueo': null,
            });
          }
          if (p.endsWith('/mi-panel/conteos/datos')) {
            return respuestaJson({'success': true, 'items': []});
          }
          if (p.endsWith('/inventory-counts/imagenes')) {
            return respuestaJson({'success': true, 'imagenes': {}});
          }
          if (p.endsWith('/inventory-counts')) {
            return respuestaJson({
              'success': true,
              'inventory_count_id': 901,
              'revision': 1,
              'por_contar': {'mas': 120, 'menos': 3},
            });
          }
          return respuestaJson({'success': false}, 404);
        }),
      );

      final estado = ConteoContarEstado(api: api, local: local, miId: 10, especifico: true);
      await estado.abrir();

      expect(estado.titulo, 'Conteo específico');
      expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/conteos/contar') && r.url.queryParameters['especifico'] == '1'), isTrue);

      estado.empezarEn({'id': 4, 'nombre': 'KIN-KIN MOTORS', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false});
      estado.agregar(
        LineaConteo(
          productId: 50,
          variationId: 50,
          sistema: 10,
          contado: 8,
          fotos: const [FotoConteo('inventory_count/foto.jpg', '28/11/2026')],
          nombre: 'Filtro Aceite',
        ),
      );

      final ok = await estado.guardarYa();
      expect(ok, isTrue);
      expect(estado.id, 901);
      expect(estado.titulo, 'Conteo #901 · Específico');
      expect(estado.deLaTienda, isNull, reason: 'En conteo específico no se exige el resto de la tienda');

      final guardado = pedidas.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/inventory-counts'));
      final cuerpo = jsonDecode(guardado.body) as Map<String, dynamic>;
      expect(cuerpo['es_especifico'], 1);

      expect(estado.textoFaltaParaTerminar, isNot(contains('todo lo de la tienda')));
    });

    test('ConteoContarEstado recupera es_especifico desde el borrador local', () async {
      final local = AlmacenEnMemoria();
      await local.guardar(
        'u7_conteo_nuevo_esp',
        jsonEncode({
          'v': 1,
          't': DateTime.now().millisecondsSinceEpoch,
          'id': null,
          'es_especifico': true,
          'marca': 'abcd1234abcd1234',
          'ubicacion': {'id': 4, 'nombre': 'KIN-KIN MOTORS', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false},
          'notas': 'Borrador esp',
          'lineas': [
            {
              'product_id': 1,
              'variation_id': 2,
              'sistema': 5,
              'contado': 3,
              'observacion': '',
              'fotos': [
                {'path': 'inventory_count/a.jpg', 'fecha': 'hoy'},
              ],
              'nombre': 'Bujía',
              'sku': 'BJ-1',
              'unidad': 'Und',
              'marca': 'NGK',
              'categoria': '',
              'precio': 4,
              'imagen': '',
            },
          ],
        }),
      );
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/mi-panel/conteos/contar')) {
            return respuestaJson({
              'success': true,
              'ubicaciones': [
                {'id': 4, 'nombre': 'KIN-KIN MOTORS', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false},
              ],
              'grupos_ficha': [],
            });
          }
          return respuestaJson({'success': true, 'items': [], 'imagenes': {}});
        }),
      );
      final estado = ConteoContarEstado(api: api, local: local, miId: 7, especifico: true);
      await estado.abrir();
      expect(estado.borrador, isNotNull);
      estado.recuperarBorrador();
      expect(estado.esEspecifico, isTrue);
      expect(estado.lineas.length, 1);
    });

    testWidgets('ConteoInventarioPantalla y ConteoPantalla muestran Iniciar conteo específico y sellos Específico', (tester) async {
      _telefono(tester);
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/mi-panel/conteo-inventario')) {
            return respuestaJson({
              'success': true,
              'puede': true,
              'yo': 3,
              'bloqueo': null,
              'abiertos': [
                {
                  'id': 80,
                  'numero': 'Conteo #80',
                  'tienda': 'KIN-KIN MOTORS',
                  'es_especifico': true,
                  'por_empaque': false,
                  'lineas': 2,
                  'sin_cantidad': 0,
                  'sin_foto': 0,
                  'listos': 2,
                  'de_la_tienda': 100,
                  'guardado_hace': 'hace 2 min',
                },
              ],
              'rechazados': [],
              'enviados': [],
              'grupos': ['Conteo de inventario'],
            });
          }
          if (r.url.path.endsWith('/mi-panel/conteos/inicio')) {
            return respuestaJson({
              'ok': true,
              'titulo': 'Conteo de inventario',
              'vistas': [
                {'clave': 'contando', 'nombre': 'Contando', 'ayuda': 'Abiertos.'},
              ],
              'fases': [
                {'numero': 1, 'nombre': 'Conteo'},
              ],
              'puede_crear': true,
              'vista': 'contando',
              'conteos': {'contando': 1},
              'items': [
                {
                  'id': 80,
                  'numero': 'Conteo #80',
                  'tienda': 'GHMOIL',
                  'ubicacion_id': 4,
                  'supervisor': 'Ana Pérez',
                  'fecha': '28/11/2026',
                  'hace': 'hace 2 min',
                  'es_especifico': true,
                  'fase': {'numero': 1, 'nombre': 'Conteo', 'color': 'primary'},
                  'estado': {'clave': 'abierto', 'texto': 'Contando', 'color': 'primary', 'detalle': ''},
                  'productos': 2,
                  'faltante_u': 0,
                  'sobrante_u': 0,
                  'monto_faltante': 0,
                  'monto_sobrante': 0,
                  'neta': 0,
                  'por_contar': {'mas': 50, 'menos': 2},
                  'lider': 'Luis Gómez',
                  'es_mio': true,
                  'por_hacer': false,
                  'acciones': [],
                },
              ],
              'ubicaciones': [],
              'mas': false,
            });
          }
          return respuestaJson({'success': true});
        }),
      );

      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Específico'), findsOneWidget);
      expect(find.text('Seguir y terminar'), findsOneWidget, reason: 'En conteo específico ignora de_la_tienda');
      expect(find.byKey(const ValueKey('ci_empezar_especifico')), findsOneWidget);

      await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cn_iniciar_especifico')), findsOneWidget);
      expect(find.text('Conteo específico'), findsOneWidget);
      expect(find.textContaining('Por contar:'), findsNothing, reason: 'No muestra por_contar en conteo específico');
    });
  });

  group('CobroEstado IVA en Bs y topeElegidas (0.9.54)', () {
    test('convierte IVA escrito en Bs según tasa y calcula topeElegidas respetando Desc.2', () {
      final estado = CobroEstado(api: Api(), local: AlmacenEnMemoria(), miId: 1);
      estado.metodo = 'transferencia';
      estado.tasaTipo = 'bcv';
      estado.tasa = 50.0;
      estado.monto = '5000'; // $100
      estado.conIva = true;
      estado.ivaMoneda = 'bs';
      estado.iva = '800'; // $16
      estado.facturas = [
        FacturaCobro(
          numero: 'F-1',
          fecha: '28/11/2026',
          total: 90,
          saldo: 90,
          vence: '2026-12-10',
          diasVencida: 0,
          yaReportado: 0,
          disponible: 90,
          desc2: 10,
          reservaDesc2: true,
          ambigua: false,
          moneda: 'bcv',
        ),
      ];
      estado.elegidas.add('F-1');

      expect(estado.ivaUsd, 16.0);
      expect(estado.paraFacturas, 84.0);
      expect(estado.topeElegidas, 80.0);

      estado.nuevo();
      expect(estado.ivaMoneda, 'usd');
      expect(estado.ivaUsd, 0.0);
    });
  });

  group('Ventas detalle PDF (0.9.54)', () {
    testWidgets('muestra el botón Compartir PDF por WhatsApp y Abrir PDF en el detalle', (tester) async {
      _telefono(tester);
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/mi-panel/ventas/factura/501')) {
            return respuestaJson({
              'id': 501,
              'numero': '125831',
              'fecha': '2026-11-28 10:10:30',
              'cliente': 'INVERSIONES PIO PIO CARS',
              'codigo': 'GHM-1096',
              'tienda': 'TECNOGHM',
              'estado': 'paid',
              'subtotal': 100,
              'total': 100,
              'pagos': [],
              'lineas': [],
            });
          }
          return respuestaJson({'ok': true});
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => abrirHojaFactura(context, api, id: 501, numero: '125831'),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('v_fac_pdf_btn')), findsOneWidget);
      expect(find.text('Compartir PDF por WhatsApp'), findsOneWidget);
      expect(find.byKey(const ValueKey('v_fac_pdf_abrir')), findsOneWidget);
    });
  });

  group('Cierre de cobros en efectivo en chat (0.9.54)', () {
    testWidgets('pinta totales de efectivo, fila de cobro y abre el detalle al pulsar Ver', (tester) async {
      _telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: MockClient((r) async {
          pedidas.add(r.url);
          if (r.url.path.endsWith('/gastos/cierre-cobros-efectivo/cobro/12')) {
            return respuestaJson({
              'success': true,
              'cobro': {
                'id': 12,
                'cliente': {'nombre': 'Repuestos Centro'},
                'metodo_label': 'Efectivo',
                'fecha_pago': '28/11/2026',
                'vendedor': 'Carlos Ruiz',
                'estado_label': 'Procesado',
                'total_usd': 120.5,
                'dolares_efectivo': 120.5,
                'bs_efectivo': 0,
                'pasos': [
                  {'label': 'Registrado', 'hecho': true, 'quien': 'Carlos', 'fecha': '2026-11-28 10:00'},
                ],
                'facturas': [
                  {'numero': '00991', 'monto': 120.5},
                ],
                'comprobantes_urls': [],
              },
            });
          }
          return respuestaJson({'success': false}, 404);
        }),
      );
      final ficha = FichaAccion.fromJson({
        'clave': 'cierre_flujo',
        'entidad_tipo': 'cierre_cobros_efectivo',
        'entidad_id': 4,
        'snapshot': {
          'formato': 'cierre_flujo',
          'subformato': 'cierre_cobros_efectivo',
          'evento': 'cerrado',
          'titulo': 'Cierre de cobros en efectivo',
          'subtitulo_dia': 'Cobros en efectivo del día 28/11/2026',
          'emoji': '💵',
          'color_cab': '#065f46',
          'cierre_id': 4,
          'n_cobros': 1,
          'cerrado_por': 'María Figueroa',
          'cerrado_en': '28/11/2026 5:00 pm',
          'totales_efectivo': {
            'declarado_usd': r'$ 120,50',
            'declarado_bs': 'Bs 450,00',
          },
          'cobros': [
            {
              'id': 12,
              'hora_12': '2:15 pm',
              'cliente': 'Repuestos Centro',
              'facturas_label': '00991',
              'recibido_por': 'María',
              'monto_texto': r'$ 120,50',
            },
          ],
          'soportes': [],
          'soporte': '/gastos/cierre-cobros-efectivo/4/pdf',
          'link': '/gastos',
        },
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: 320,
                  child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('ficha_cierre_cobros_efectivo')), findsOneWidget);
      expect(find.text('DÓLARES EN EFECTIVO'), findsOneWidget);
      expect(find.text('BOLÍVARES EN EFECTIVO'), findsOneWidget);
      expect(find.text('#12 · Repuestos Centro'), findsOneWidget);
      expect(find.byKey(const ValueKey('ccef_ver_12')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ccef_ver_12')));
      await tester.pumpAndSettle();

      expect(pedidas.any((u) => u.path.endsWith('/gastos/cierre-cobros-efectivo/cobro/12')), isTrue);
      expect(find.text('💵 Detalle del Cobro #12'), findsOneWidget);
      expect(find.text('Repuestos Centro'), findsWidgets);
    });
  });
}
