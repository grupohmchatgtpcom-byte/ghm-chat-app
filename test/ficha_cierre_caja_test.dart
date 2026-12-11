import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_cierre_caja.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

FichaAccion fichaCierre(int id, {Map<String, dynamic>? extra}) => FichaAccion(
      clave: 'cierre_caja',
      entidadTipo: 'cierre_caja',
      entidadId: id,
      snapshot: {
        'formato': 'evento',
        'evento': 'completo',
        'titulo': 'Cierre de caja',
        'emoji': '🧾',
        'id': '$id',
        'cajero': 'ANDREA MOTORS',
        'dia': 'lun',
        'fecha': '24/11/2026',
        'tiendas': 'DALE MOTORS',
        'operaciones': '84,12',
        'total': '84,01',
        'diferencia': '-0,11',
        'color': 'aviso',
        'quien': 'ANDREA MOTORS',
        'cuando': '24/11/2026 5:37 pm',
        ...?extra,
      },
    );

Map<String, dynamic> estadoVivo576({
  String clave = 'por_recibir',
  String estado = 'Cerrada · por recibir',
  bool porRecibir = true,
  bool recibido = false,
  bool verificado = false,
  bool devuelto = false,
  bool diaFirmado = false,
  bool eliminado = false,
  bool puedeRecibir = true,
  bool puedeVerificar = false,
  bool puedeAbrir = true,
  Map<String, dynamic>? devolucionActiva,
}) =>
    {
      'eliminado': eliminado,
      'es_cobranza': false,
      'estado_clave': clave,
      'estado': estado,
      'pasos': [
        {'clave': 'cerrada', 'etiqueta': 'Cerrada', 'estado': 'ok'},
        {'clave': 'recibida', 'etiqueta': 'Recibida', 'estado': devuelto ? 'warn' : (recibido || verificado ? 'ok' : 'actual')},
        {'clave': 'verificada', 'etiqueta': 'Verificada', 'estado': verificado ? 'ok' : (recibido ? 'actual' : 'pendiente')},
      ],
      'por_recibir': porRecibir,
      'recibido': recibido,
      'verificado': verificado,
      'devuelto': devuelto,
      'dia_firmado': diaFirmado,
      'operaciones': '84,12',
      'total': '84,01',
      'diferencia': '-0,11',
      'color': 'aviso',
      'con_faltante': false,
      'faltante': '',
      'recibido_por': recibido ? 'Rita' : '',
      'recibido_en': recibido ? '25/11/2026 9:45 am' : '',
      'verificado_por': verificado ? 'Carlos' : '',
      'verificado_en': verificado ? '25/11/2026 10:00 am' : '',
      'devolucion_activa': devolucionActiva,
      'historial': [
        {'evento': 'creado', 'etiqueta': 'Cierre creado', 'quien': 'ANDREA MOTORS', 'cuando': '24/11/2026 5:35 pm', 'observacion': '', 'tono': 'neutral'},
        {'evento': 'devuelto', 'etiqueta': 'Devuelto para corrección', 'quien': 'Rita', 'cuando': '25/11/2026 9:10 am', 'observacion': 'Foto borrosa', 'tono': 'warn'},
      ],
      'soportes': [
        {'e': 'Transferencia PDF', 'url': '/uploads/caja_tienda_soportes/doc.pdf', 'pdf': true, 'tienda': 'DALE MOTORS'},
      ],
      'cajas': [
        {
          'tienda': 'DALE MOTORS',
          'numero': 1,
          'guardada': true,
          'cobrado': '84,01',
          'dif': '-0,11',
          'observacion': '',
          'campos': [
            {'e': r'$ Efectivo', 'v': r'$ 20,00', 'g': 'dolares'},
            {'e': 'Punto TESORO', 'v': 'Bs 3.500,00', 'g': 'bolivares'},
            {'e': r'Tasa del día (Bs/$)', 'v': '58,20', 'g': 'operaciones'},
          ],
          'soportes': const [],
        },
      ],
      'puede_recibir': puedeRecibir,
      'puede_verificar': puedeVerificar,
      'puede_abrir_herramienta': puedeAbrir,
    };

void main() {
  setUp(() {
    TarjetaCierreCaja.limpiarCache();
  });

  testWidgets('hidrata múltiples fichas en un solo lote y muestra pasos, devolución activa, desglose, soportes e historial', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(
      cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/caja-tienda/chat/estados')) {
          return respuestaJson({
            'success': true,
            'estados': {
              '576': estadoVivo576(
                devolucionActiva: {
                  'por': 'Rita',
                  'en': '25/11/2026 2:15 pm',
                  'observacion': 'El soporte del punto está borroso',
                  'n': 2,
                  'items': ['Punto TESORO (Bs 3.500,00)', 'Soporte Punto TESORO rechazado'],
                },
              ),
              '577': estadoVivo576(
                clave: 'verificado',
                estado: 'Verificado',
                porRecibir: false,
                recibido: true,
                verificado: true,
                puedeRecibir: false,
                puedeVerificar: false,
                puedeAbrir: true,
              ),
            },
          });
        }
        return respuestaJson({'success': true, 'permisos': {'recibir': true, 'verificar': false}, 'cierre': {'id': 576, 'tiendas': 'DALE MOTORS', 'cajero': 'ANDREA MOTORS', 'dia': 'lun', 'fecha': '24/11/2026', 'total': '84,01', 'diferencia': '-0,11', 'color': 'aviso', 'cajas': []}});
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: Column(
              children: [
                TarjetaFicha(ficha: fichaCierre(576), contexto: ContextoFicha(api: api, conv: 10)),
                const SizedBox(height: 12),
                TarjetaFicha(ficha: fichaCierre(577), contexto: ContextoFicha(api: api, conv: 10)),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final lote = pedidos.where((p) => p.url.path.endsWith('/caja-tienda/chat/estados')).toList();
    expect(lote, hasLength(1), reason: 'las fichas pintadas en el mismo cuadro salen en una sola petición');
    final idsPedidas = lote.single.url.queryParameters['ids']!.split(',').toSet();
    expect(idsPedidas, {'576', '577'});

    // Pasos, chip de estado y devolución activa.
    expect(find.text('Cerrada'), findsAtLeastNWidgets(1));
    expect(find.text('Recibida'), findsAtLeastNWidgets(1));
    expect(find.text('Verificada'), findsAtLeastNWidgets(1));
    expect(find.text('Cerrada · por recibir'), findsOneWidget);
    expect(find.text('Verificado · Carlos'), findsOneWidget);
    expect(find.textContaining('Devuelto para corrección por Rita'), findsOneWidget);
    expect(find.text('«El soporte del punto está borroso»'), findsOneWidget);
    expect(find.text('• Punto TESORO (Bs 3.500,00)'), findsOneWidget);

    // Desglose, soportes e historial.
    expect(find.text(r'$ Efectivo'), findsAtLeastNWidgets(1));
    expect(find.text(r'$ 20,00'), findsAtLeastNWidgets(1));
    expect(find.text('Punto TESORO'), findsAtLeastNWidgets(1));
    expect(find.text('Bs 3.500,00'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Tasa del día (Bs/\$): 58,20'), findsAtLeastNWidgets(1));
    expect(find.text('SOPORTES (1)'), findsAtLeastNWidgets(1));
    expect(find.textContaining('PDF · Soporte 1'), findsAtLeastNWidgets(1));
    expect(find.text('Cierre creado'), findsAtLeastNWidgets(1));
    expect(find.text('«Foto borrosa»'), findsAtLeastNWidgets(1));

    // Botones según permisos vivos y navegación a CierrePantalla.
    expect(find.text('✓ Recibir caja'), findsOneWidget);
    expect(find.text('✓ Caja verificada'), findsOneWidget);

    await tester.ensureVisible(find.text('✓ Recibir caja'));
    await tester.tap(find.text('✓ Recibir caja'));
    await tester.pumpAndSettle();
    expect(pedidos.any((p) => p.url.path.endsWith('/caja-tienda/chat/cierres/576')), isTrue);
  });

  testWidgets('botones según permisos: verificar, ver devolución y cierre eliminado', (tester) async {
    final api = Api(
      cliente: MockClient((r) async => respuestaJson({
            'success': true,
            'estados': {
              '601': estadoVivo576(
                clave: 'recibido',
                estado: 'Recibida · por verificar',
                porRecibir: false,
                recibido: true,
                diaFirmado: true,
                puedeRecibir: false,
                puedeVerificar: true,
              ),
              '602': estadoVivo576(
                clave: 'devuelto',
                estado: 'Devuelto',
                porRecibir: false,
                devuelto: true,
                puedeRecibir: false,
                puedeVerificar: false,
                puedeAbrir: true,
              ),
              '603': estadoVivo576(
                clave: 'eliminado',
                estado: 'Eliminado',
                eliminado: true,
                porRecibir: false,
                puedeRecibir: false,
                puedeVerificar: false,
                puedeAbrir: false,
              ),
            },
          })),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: Column(
              children: [
                TarjetaFicha(ficha: fichaCierre(601), contexto: ContextoFicha(api: api)),
                TarjetaFicha(ficha: fichaCierre(602), contexto: ContextoFicha(api: api)),
                TarjetaFicha(ficha: fichaCierre(603), contexto: ContextoFicha(api: api)),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Recibida · por verificar · Rita'), findsOneWidget);
    expect(find.text('🔒 Día firmado en Flujo de caja'), findsOneWidget);
    expect(find.text('✓ Verificar caja'), findsOneWidget);
    expect(find.text('↩ Ver devolución'), findsOneWidget);
    expect(find.text('🗑️ CIERRE ELIMINADO'), findsOneWidget);
  });

  testWidgets('si /estados falla muestra el snapshot sin lanzar excepciones', (tester) async {
    final api = Api(
      cliente: MockClient((_) async => http.Response('{"error":"boom"}', 500)),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: TarjetaFicha(ficha: fichaCierre(700), contexto: ContextoFicha(api: api)),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('DALE MOTORS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('botones de tienda en ficha: Cuadrar caja y Ver mi cierre', (tester) async {
    final rutasPedidas = <String>[];
    final api = Api(
      cliente: MockClient((r) async {
        rutasPedidas.add(r.url.path);
        if (r.url.path.endsWith('/caja-tienda/chat/estados')) {
          return respuestaJson({
            'success': true,
            'estados': {
              '801': estadoVivo576(
                clave: 'devuelto',
                estado: 'Devuelto',
                porRecibir: false,
                devuelto: true,
                puedeRecibir: false,
                puedeVerificar: false,
                puedeAbrir: false,
              )..['puede_cuadrar'] = true..['puede_mi_cierre'] = true,
              '802': estadoVivo576(
                clave: 'por_recibir',
                estado: 'Cerrada · por recibir',
                porRecibir: true,
                puedeRecibir: false,
                puedeVerificar: false,
                puedeAbrir: false,
              )..['puede_cuadrar'] = false..['puede_mi_cierre'] = true,
            },
          });
        }
        if (r.url.path.endsWith('/caja-tienda/cierres/801/cuadrar/datos')) {
          return respuestaJson({
            'cierre': {'id': 801, 'cajero': 'ANDREA', 'fecha': '26/11/2026', 'tiendas': 'DALE MOTORS'},
            'devolucion': {},
            'ventas': const [],
            'cajas': const [],
          });
        }
        if (r.url.path.endsWith('/caja-tienda/mi-cierre/cierre/802')) {
          return respuestaJson({
            'success': true,
            'cierre': {
              'id': 802,
              'fecha': '26/11/2026',
              'dia': 'jue',
              'cajero': 'ANDREA',
              'tiendas': 'DALE MOTORS',
              'estado': 'Cerrada · por recibir',
              'pasos': const [],
              'cajas': const [],
            },
          });
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: Column(
              children: [
                TarjetaFicha(ficha: fichaCierre(801), contexto: ContextoFicha(api: api)),
                TarjetaFicha(ficha: fichaCierre(802), contexto: ContextoFicha(api: api)),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('🔧 Cuadrar caja'), findsOneWidget);
    expect(find.text('🏪 Ver mi cierre'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('btn_cuadrar_caja_801')));
    await tester.tap(find.byKey(const ValueKey('btn_cuadrar_caja_801')));
    await tester.pumpAndSettle();
    expect(rutasPedidas.any((p) => p.endsWith('/caja-tienda/cierres/801/cuadrar/datos')), isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('btn_ver_mi_cierre_802')));
    await tester.tap(find.byKey(const ValueKey('btn_ver_mi_cierre_802')));
    await tester.pumpAndSettle();
    expect(rutasPedidas.any((p) => p.endsWith('/caja-tienda/mi-cierre/cierre/802')), isTrue);
  });

  testWidgets('destaca el apartado propio de Vuelto por API Banesco sin duplicarlo en el desglose', (tester) async {
    final api = Api(
      cliente: MockClient((r) async => respuestaJson({
            'ok': true,
            'estados': {
              '803': {
                ...estadoVivo576(),
                'cajas': [
                  {
                    'tienda': 'DALE MOTORS',
                    'numero': 1,
                    'cobrado': '84,01',
                    'campos': [
                      {'c': 'dolares', 'e': r'$ Efectivo', 'v': r'$ 50,00', 'g': 'dolares'},
                      {'c': 'vuelto_bs:pago_movil_banesco_bs', 'e': 'Vuelto en Pago Móvil Banesco', 'v': '-Bs 1.250,00', 'g': 'bolivares'},
                      {'c': 'bs_efectivo', 'e': 'Bs Efectivo', 'v': 'Bs 500,00', 'g': 'bolivares'},
                    ],
                  },
                ],
              },
            },
          })),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TarjetaFicha(
            ficha: fichaCierre(803),
            contexto: ContextoFicha(api: api, mensajeId: 50, conv: 10),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cierre_vuelto_api_banesco')), findsOneWidget);
    expect(find.text('🏦 Vuelto por API Banesco (Pago Móvil)'), findsOneWidget);
    expect(find.text('-Bs 1.250,00'), findsOneWidget);
    expect(find.text('Vuelto en Pago Móvil Banesco'), findsNothing);
    expect(find.text('Bs Efectivo'), findsOneWidget);
  });
}
