import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/api/hora_servidor.dart';
import 'package:chat_ghm/api/visitas_offline.dart';
import 'package:chat_ghm/asistencia/reloj_servidor.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/visita_estado.dart';
import 'package:chat_ghm/pantallas/mis_clientes.dart';
import 'package:chat_ghm/pantallas/visita_nueva.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

Future<void> _darVueltas(WidgetTester tester, bool Function() hasta, {int maximo = 150}) async {
  for (var i = 0; i < maximo && !hasta(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

String? _campoMultipart(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

Future<void> _tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void _pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _datosEval(int clienteId, String nombre, {List<Map<String, dynamic>> facturas = const []}) => {
      'success': 1,
      'cliente': {
        'id': clienteId,
        'nombre': nombre,
        'ci': 'J-999',
        'mobile': '04141112233',
        'direccion': 'Av. Principal',
        'position': '9.7457,-63.1832',
        'tiene_ubicacion': true,
        'tiene_entrega': true,
        'pendiente_entrega': false,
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
      'facturas_vencidas': facturas,
      'comprobantes': const [],
    };

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('visitas_off_f3_');
    HoraServidor.reiniciar();
    VisitasOffline.reiniciarParaPruebas();
    ColaVisitasOffline.reiniciarParaPruebas();
    VisitasOffline.carpetaDePrueba = Directory('${tmp.path}/visitas_offline');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    HoraServidor.reiniciar();
    VisitasOffline.reiniciarParaPruebas();
    ColaVisitasOffline.reiniciarParaPruebas();
    Borrador.carpetaDePrueba = null;
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('HoraServidor conserva ancla monotónica al reiniciar la app sin red ni reloj confiable', () async {
    final local = AlmacenEnMemoria();
    HoraServidor.local = local;
    var elapsed = 100000;
    const arranques = 5;
    var pared = DateTime(2026, 12, 3, 10, 0, 0);
    HoraServidor.reloj = () => pared;
    HoraServidor.arranque = () async => (transcurrido: elapsed, arranques: arranques);

    HoraServidor.anclar('2026-12-03T10:00:00-04:00');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(HoraServidor.conocida, isTrue);

    // Simula cerrar la app, mover el reloj del teléfono a ayer y pasar 15 minutos reales offline.
    HoraServidor.reiniciar();
    elapsed = 100000 + (15 * 60 * 1000);
    pared = DateTime(2026, 12, 2, 2, 0, 0);
    HoraServidor.reloj = () => pared;
    HoraServidor.arranque = () async => (transcurrido: elapsed, arranques: arranques);

    await HoraServidor.restaurarAnclaDe(local);
    expect(HoraServidor.conocida, isTrue);
    expect(HoraServidor.formatoSql(HoraServidor.ahora()), '2026-12-03 10:15:00');
  });

  test('VisitasOffline prepara ruta/cartera, filtra offline y sintetiza evaluación de cliente nunca abierto', () async {
    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/rutas/chat/inicio')) {
          return respuestaJson({'success': true, 'hoy': '2026-12-03', 'puede_armar': true});
        }
        if (p.endsWith('/rutas/chat/mi-ruta')) {
          return respuestaJson({
            'success': true,
            'vendedor_id': 7,
            'fecha': '2026-12-03',
            'puede_evaluar': true,
            'ruta': {
              'id': 77,
              'nombre': 'Mi ruta',
              'estado': 'pendiente',
              'total': 1,
              'visitados': 0,
              'paradas': [
                {'id': 301, 'orden': 1, 'contact_id': 10, 'nombre': 'Bodega Uno', 'estado': 'pendiente', 'direccion': 'Centro', 'mobile': '04140001111'},
              ],
            },
          });
        }
        if (p.endsWith('/rutas/chat/ruta-asignada')) {
          return respuestaJson({'success': true, 'rutas': [], 'puede_evaluar': true});
        }
        if (p.endsWith('/rutas/chat/mis-clientes')) {
          final pag = r.url.queryParameters['pagina'] ?? '1';
          if (pag == '1') {
            return respuestaJson({
              'success': true,
              'hay_mas': true,
              'conteos': {'todos': 2},
              'clientes': [
                {
                  'id': 10,
                  'nombre': 'Bodega Uno',
                  'rif': 'J-100',
                  'mobile': '04140001111',
                  'con_deuda': false,
                  'deuda': 0,
                  'pendiente': false,
                  'asignado': false,
                  'ultima_visita': null,
                  'dias_sin_visitar': null,
                  'dias_vencidos': 0,
                },
              ],
            });
          }
          return respuestaJson({
            'success': true,
            'hay_mas': false,
            'clientes': [
              {
                'id': 99,
                'nombre': 'Súper Mercado El Sol',
                'rif': 'J-999999',
                'mobile': '04249998877',
                'direccion': 'Av. Las Palmas',
                'position': '9.75,-63.19',
                'con_deuda': true,
                'deuda': 245.5,
                'pendiente': true,
                'asignado': true,
                'ultima_visita': null,
                'dias_sin_visitar': null,
                'dias_vencidos': 45,
              },
            ],
          });
        }
        if (p.endsWith('/rutas/evaluar/10/datos')) {
          return respuestaJson(_datosEval(10, 'Bodega Uno'));
        }
        return respuestaJson({'success': false}, 404);
      }),
    )..token = 't';

    final resumen = await VisitasOffline.instancia.prepararRutaOffline(api, usuarioId: 7);
    expect(resumen.clientes, 2);
    expect(resumen.paradasPreparadas, 1);
    expect(resumen.tienePlantilla, isTrue);

    // Buscador y filtro locales cuando ya no hay internet.
    final filtrados = await VisitasOffline.instancia.consultarClientesLocal(7, filtro: 'con_deuda', buscar: 'sol');
    expect(filtrados, isNotNull);
    expect((filtrados!['clientes'] as List).length, 1);
    expect((filtrados['clientes'] as List).first['id'], 99);
    expect(filtrados['deuda_total'], closeTo(245.5, 0.01));

    // Cliente 99 nunca abrió su evaluación en línea: se sintetiza usando plantilla maestra + cartera local.
    final eval99 = await VisitasOffline.instancia.obtenerDatosEvaluacion(7, 99, paradaId: 505, rutaId: 88);
    expect(eval99, isNotNull);
    expect(eval99!['_sintetizado'], isTrue);
    expect((eval99['plantilla'] as List).length, 1);
    expect((eval99['cliente'] as Map)['nombre'], 'Súper Mercado El Sol');
    expect((eval99['cliente'] as Map)['ci'], 'J-999999');
  });

  testWidgets('Visita sin señal guarda con hora real (10:15), pinta badge en MisClientes y sube sola luego (16:40)', (tester) async {
    _pantallaGrande(tester);
    final local = AlmacenEnMemoria();
    var hayRed = true;
    var llegadaHoraEnviada = '';
    var obsFacturaEnviada = '';
    final enviosVisita = <({String? fechaVisita, String? claveOffline, String? obs0, int fotos, String? horaLlegada})>[];

    final ahoraFijo = DateTime(2026, 12, 3, 10, 15, 24);
    HoraServidor.local = local;
    HoraServidor.reloj = () => ahoraFijo;
    HoraServidor.arranque = () async => (transcurrido: 50000, arranques: 2);
    HoraServidor.anclar('2026-12-03T10:15:24-04:00');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

    // Foto de cámara simulada.
    final foto = File('${tmp.path}/cache/visita_campo.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_png);

    // Pre-carga cliente 55 offline (con una factura vencida).
    await tester.runAsync(() => VisitasOffline.instancia.aprenderDeDatos(
          3,
          55,
          _datosEval(
            55,
            'Bodega La Esquina',
            facturas: [
              {'id': 410, 'tipo': 'Factura', 'numero': 'F-410', 'fecha': '2026-10-01', 'vence': '2026-10-15', 'dias_vencidos': 49, 'total': 120.0, 'pagado': 0.0, 'saldo': 120.0, 'observaciones': []},
            ],
          ),
        ));

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (!hayRed) throw http.ClientException('Sin señal');
        if (p.endsWith('/arranque')) {
          return respuestaJson({
            'ok': true,
            'usuario': {'id': 3, 'nombre': 'Ana', 'usuario': 'ana'},
            'servidor': {'ahora': '2026-12-03T10:15:24-04:00'},
          });
        }
        if (p.endsWith('/ajax/conversaciones') || p.endsWith('/ajax/carpetas')) {
          return respuestaJson({'conversaciones': [], 'carpetas': []});
        }
        if (p.endsWith('/rutas/chat/inicio')) {
          return respuestaJson({'success': true, 'hoy': '2026-12-03', 'puede_armar': true, 'yo': {'id': 3, 'nombre': 'Ana'}});
        }
        if (p.endsWith('/rutas/chat/mi-ruta')) {
          return respuestaJson({
            'success': true,
            'vendedor_id': 3,
            'fecha': '2026-12-03',
            'puede_evaluar': true,
            'ruta': {
              'id': 77,
              'nombre': 'Ruta Jueves',
              'estado': 'pendiente',
              'total': 1,
              'visitados': 0,
              'paradas': [
                {'id': 301, 'orden': 1, 'contact_id': 55, 'nombre': 'Bodega La Esquina', 'estado': 'pendiente', 'direccion': 'Av. Principal'},
              ],
            },
          });
        }
        if (p.endsWith('/rutas/evaluar/55/datos')) {
          return respuestaJson(_datosEval(55, 'Bodega La Esquina'));
        }
        if (p.endsWith('/rutas/planificadas/77/clientes/301/llegada')) {
          llegadaHoraEnviada = r.body;
          return respuestaJson({'success': true, 'hora': '10:15'});
        }
        if (p.endsWith('/rutas/evaluar/55/factura/410/observacion')) {
          obsFacturaEnviada = r.body;
          return respuestaJson({
            'success': 1,
            'nueva': 8801,
            'observaciones': [
              {'observacion': 'Promete pagar el lunes', 'usuario': 'Ana', 'fecha': '2026-12-03'},
            ],
          });
        }
        if (p.endsWith('/rutas/evaluar/55') && r.method == 'POST') {
          final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
          enviosVisita.add((
            fechaVisita: _campoMultipart(cuerpo, 'fecha_visita'),
            claveOffline: _campoMultipart(cuerpo, 'clave_offline'),
            obs0: _campoMultipart(cuerpo, 'obs_factura[0]'),
            fotos: RegExp('filename="visita\\.(?:jpg|png)"').allMatches(cuerpo).length,
            horaLlegada: _campoMultipart(cuerpo, 'hora_llegada'),
          ));
          return respuestaJson({'success': 1, 'msg': 'Visita registrada', 'visita_id': 912, 'ficha_chat': 50});
        }
        return respuestaJson({'success': true});
      }),
    )..token = 't';

    final app = AppEstado(api: api, almacen: AlmacenFalso('t'), local: local);
    await tester.runAsync(() => app.iniciar());

    // Cortar internet antes de abrir MisClientes -> Visita.
    hayRed = false;
    bool? resultadoVisita;
    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () async {
                      resultadoVisita = await abrirVisita(
                        context,
                        api,
                        cliente: 55,
                        parada: 301,
                        ruta: 77,
                        leerGps: ({bool pedirPermiso = true}) async => const LecturaGps(estado: 'ok', lat: 9.7457, lon: -63.1832, precision: 8),
                        local: local,
                        miId: 3,
                        tomarFoto: (_) async => foto.path,
                        colaVisitas: ColaVisitasOffline.instancia,
                        relojServidor: RelojServidor(local),
                      );
                    },
                    child: const Text('ir_visita'),
                  ),
                  TextButton(
                    onPressed: () => abrirMisClientes(context, api, conv: 1),
                    child: const Text('ir_clientes'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Completar la visita entera sin señal.
    await tester.tap(find.text('ir_visita'));
    await _darVueltas(tester, () => find.text('Bodega La Esquina').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sin conexión: puedes hacer la visita completa'), findsOneWidget);

    await _tocar(tester, find.text('Sí, estoy aquí'));
    await _tocar(tester, find.text('Continuar ›'));

    await _tocar(tester, find.text('Iniciar visita con evaluación'));
    await _darVueltas(tester, () => find.text('¿El cliente tiene factura vencida?').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    // Anotar observación de factura vencida sin señal (sin red debe guardarla en local y permitir avanzar).
    await tester.enterText(find.byType(TextField).last, 'Promete pagar el lunes');
    await _tocar(tester, find.text('Guardar observación'));
    await _darVueltas(tester, () => find.text('Observación guardada').evaluate().isNotEmpty || find.textContaining('Guardada sin señal').evaluate().isNotEmpty);

    await _tocar(tester, find.text('Siguiente ›'));
    await _darVueltas(tester, () => find.text('Foto 1').evaluate().isNotEmpty);
    await _tocar(tester, find.text('Foto 1'));
    await _tocar(tester, find.text('Elegir de la galería'));
    await _darVueltas(tester, () => find.byType(Image).evaluate().isNotEmpty);

    await _tocar(tester, find.text('Siguiente ›'));
    await _darVueltas(tester, () => find.text('Ir al cierre ›').evaluate().isNotEmpty);
    await _tocar(tester, find.text('Ir al cierre ›'));

    await _tocar(tester, find.text('💵 Cobró'));
    await tester.ensureVisible(find.text('💾 Guardar visita'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('💾 Guardar visita'));
    await _darVueltas(tester, () => resultadoVisita == true);
    await tester.pumpAndSettle();
    expect(resultadoVisita, isTrue);

    // La foto se copió fuera de cache y se encoló con la hora 10:15:24.
    final cola = ColaVisitasOffline.instancia.pendientesDe(3);
    expect(cola.length, 1);
    expect(cola.first.fechaVisita, '2026-12-03 10:15:24');
    expect(cola.first.obsFacturasPendientes.length, 1);
    expect(cola.first.llegadaPendiente, isTrue);
    expect(File(cola.first.fotos.first).existsSync(), isTrue);

    // Al entrar a MisClientes, muestra el banner y la pastilla ⏳ Guardada sin señal 10:15.
    hayRed = true;
    await _tocar(tester, find.text('ir_clientes'));
    await _darVueltas(tester, () => find.text('⏳ Guardada sin señal 10:15').evaluate().isNotEmpty);
    expect(find.textContaining('1 visita guardada sin señal (10:15)'), findsOneWidget);
    expect(find.text('⏳ Guardada sin señal 10:15'), findsOneWidget);

    // Avanzar reloj a las 16:40 y disparar vaciarCola() desde ChatsEstado.
    HoraServidor.reloj = () => DateTime(2026, 12, 3, 16, 40, 0);
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local, miId: 3);
    await tester.runAsync(() => chats.vaciarCola());
    chats.dispose();

    expect(enviosVisita.length, 1);
    expect(enviosVisita.first.fechaVisita, '2026-12-03 10:15:24');
    expect(enviosVisita.first.horaLlegada, '2026-12-03 10:15:24');
    expect(enviosVisita.first.obs0, '8801');
    expect(enviosVisita.first.fotos, 1);
    expect(enviosVisita.first.claveOffline, cola.first.clave);
    expect(Uri.splitQueryString(llegadaHoraEnviada)['hora_llegada'], '2026-12-03 10:15:24');
    expect(Uri.splitQueryString(obsFacturaEnviada)['observacion'], 'Promete pagar el lunes');
    expect(ColaVisitasOffline.instancia.pendientesDe(3), isEmpty);
  });
}
