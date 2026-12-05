import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/asistencia/motor_rostros.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_devoluciones.dart';
import 'package:chat_ghm/pantallas/rostro_autoriza.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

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

/// `mi-panel/proceso/devoluciones/{id}` (`EnElProceso::detalle`). Con [nuevo], el del 9 nov 2026: fotos opcionales
/// (`admite_fotos`) y, con [rostro], el rostro de quien autoriza en almacén (`pide_rostro`).
Map<String, dynamic> detalleJson({
  String tipo = 'contado',
  List<String> acciones = const ['aprobar', 'rechazar'],
  bool fotos = false,
  bool nuevo = false,
  bool rostro = false,
  List<Map<String, dynamic>>? historial,
}) =>
    {
      'success': true,
      ...filaJson(tipo: tipo, acciones: acciones),
      'lineas': [
        {'id': 5, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2.0, 'unidad': 'Und', 'imagen': null, 'precio': 10.0, 'subtotal': 20.0},
      ],
      'historial': historial ??
          [
            {'label': 'Solicitada', 'quien': 'Ana Pérez', 'cuando': '27/10 10:48', 'notas': '', 'fotos': []},
          ],
      'fotos': [],
      'factura_info': {'numero': 'F-0100', 'fecha': '27/10/2026', 'total': 100.0, 'tienda': 'GHM Maturín'},
      'requiere_fotos': nuevo ? false : fotos,
      if (nuevo) ...{
        'admite_fotos': true,
        'pide_rostro': rostro,
        'rostro_url': 'https://sistema.grupohmvenezuela.com/chat/mi-panel/proceso/devoluciones/31/rostro',
      },
      'url': 'https://sistema.grupohmvenezuela.com/return-requests/31',
    };

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

/// El motor de rostros sin cámara: «Tomar ahora» entrega una captura con este descriptor, y [espejo] es el de la otra
/// orientación (null: el motor no lo da).
class _MotorFalso extends MotorDeRostros {
  _MotorFalso(this.descriptor, {this.espejo});

  final List<double> descriptor;
  final List<double>? espejo;
  int tomadas = 0;
  int reanudado = 0;
  int espejosPedidos = 0;

  @override
  bool get listo => true;
  @override
  String? get error => null;
  @override
  double get progreso => 1;
  @override
  String get fase => 'buscando';
  @override
  String get aviso => 'Mira a la cámara';
  @override
  String get calculo => 'wasm';
  @override
  double? get avance => null;
  @override
  Future<void> preparar(Map<String, dynamic> motor) async {}
  @override
  Future<void> pausar() async {}
  @override
  Future<void> reanudar() async => reanudado++;
  @override
  Future<void> tomarAhora() async {
    tomadas++;
    alCapturar?.call([descriptor], Uint8List.fromList(_png));
  }

  @override
  Future<void> voltear() async {}
  @override
  Future<void> apagarCamara() async {}
  @override
  Future<void> encenderCamara() async {}
  @override
  Future<List<List<double>>> analizar(Uint8List jpeg) async => [descriptor];
  @override
  Future<List<List<double>>> otraOrientacion() async {
    espejosPedidos++;
    final e = espejo;
    return e == null ? const [] : [e];
  }

  @override
  Widget vista() => const SizedBox.shrink();
}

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

  testWidgets('con un servidor anterior al 9 nov, en crédito sin aprobar verificar y rechazar piden la foto de la mercancía', (tester) async {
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

  group('desde el 9 nov 2026: el rostro de quien autoriza y las fotos opcionales', () {
    late Directory carpeta;

    setUp(() {
      carpeta = Directory.systemTemp.createTempSync('devolucion');
      final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
      camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    });

    tearDown(() {
      camaraDePrueba = null;
      motorDeRostrosDePrueba = null;
      carpeta.deleteSync(recursive: true);
    });

    /// La hoja, empujada desde un botón (al terminar un paso se cierra sola, de vuelta a la lista).
    Future<void> abrirHoja(WidgetTester tester, Api api, Map<String, dynamic> fila, {Future<QuienAutoriza?> Function(BuildContext, int)? identificar}) async {
      // Con su Scaffold: el aviso del paso sale al volver.
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(
                builder: (_) => ProcesoDevolucionPantalla(api: api, devolucion: fila, identificar: identificar),
              )),
              child: const Text('abrir hoja'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir hoja'));
      await tester.pumpAndSettle();
    }

    testWidgets('verificar en almacén pide el rostro de quien autoriza y manda su token', (tester) async {
      telefonoAlto(tester);
      final pedidas = <http.Request>[];
      const acciones = ['verificar', 'rechazar'];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return respuestaJson({'success': 1, 'msg': 'Solicitud ahora en estado: Verificada por almacén.'});
        return respuestaJson(detalleJson(tipo: 'credito', acciones: acciones, nuevo: true, rostro: true));
      }));
      var pedidos = 0;
      await abrirHoja(tester, api, filaJson(tipo: 'credito', acciones: acciones), identificar: (_, id) async {
        pedidos++;
        expect(id, 31);
        return const QuienAutoriza(token: 'tok-1', nombre: 'Luis Gómez', cargo: 'Almacenista');
      });

      expect(find.text('👤 Quién autoriza en almacén'), findsOneWidget);
      expect(find.text('obligatorio'), findsOneWidget);
      expect(find.text('📷 Foto de la mercancía'), findsOneWidget);
      expect(find.text('opcional · hasta 5'), findsOneWidget, reason: 'la mercancía ya no es obligatoria');
      expect(find.text('🧾 Foto de la factura'), findsOneWidget);
      expect(find.text('opcional · hasta 3'), findsOneWidget);

      await tester.tap(find.text('✓ Mercancía verificada'));
      await tester.pumpAndSettle();
      expect(find.text('Falta identificar con el rostro a quien autoriza en almacén: es obligatorio.'), findsOneWidget);
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('rostro')));
      await tester.pumpAndSettle();
      expect(pedidos, 1);
      expect(find.text('Luis Gómez'), findsOneWidget);
      expect(find.text('Almacenista'), findsOneWidget);
      expect(find.text('✓ Reconocido por su rostro'), findsOneWidget);
      expect(find.text('Tomar otra vez'), findsOneWidget);

      await tester.tap(find.text('✓ Mercancía verificada'));
      await tester.pumpAndSettle();
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/mi-panel/proceso/devoluciones/31/verificar'));
      expect(envio.bodyFields['autoriza_token'], 'tok-1');
      expect(find.text('Solicitud ahora en estado: Verificada por almacén.'), findsOneWidget);
    });

    testWidgets('aprobar no pide el rostro y lleva la foto de la factura en soportes_factura[]', (tester) async {
      telefonoAlto(tester);
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Listo.'});
        }
        return respuestaJson(detalleJson(nuevo: true));
      }));
      await abrirHoja(tester, api, filaJson());
      expect(find.text('👤 Quién autoriza en almacén'), findsNothing, reason: 'el rostro solo se pide al verificar');

      final boton = find.byKey(const ValueKey('camara-factura'));
      await tester.ensureVisible(boton);
      await tester.pumpAndSettle();
      await tester.tap(boton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('✓ Aprobar'));
      for (var i = 0; i < 100 && enviados.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }

      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/devoluciones/31/aprobar'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect('name="soportes_factura[]"'.allMatches(cuerpo), hasLength(1));
      expect(cuerpo, isNot(contains('name="soportes[]"')), reason: 'no se tomó ninguna de la mercancía');
      expect(cuerpo, isNot(contains('autoriza_token')));
      await tester.pumpAndSettle();
    });

    testWidgets('el historial dice quién autorizó en almacén y enseña las fotos de la factura', (tester) async {
      telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleJson(nuevo: true, historial: [
            {'label': 'Solicitada', 'quien': 'Ana Pérez', 'cuando': '27/10 10:48', 'notas': '', 'fotos': [], 'fotos_factura': [], 'autoriza': null},
            {
              'label': 'Verificada por almacén',
              'quien': 'Pedro Ruiz',
              'cuando': '09/11 11:20',
              'notas': '',
              'fotos': [],
              'fotos_factura': ['https://sistema.grupohmvenezuela.com/uploads/devoluciones_factura/f1.jpg'],
              'autoriza': {'nombre': 'Luis Gómez', 'cargo': 'Almacenista', 'foto': null},
            },
          ]))));
      await abrirHoja(tester, api, filaJson());
      await tester.scrollUntilVisible(find.text('Autorizó en almacén'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Autorizó en almacén'), findsOneWidget);
      expect(find.text('Luis Gómez'), findsOneWidget);
      expect(find.text('Almacenista'), findsOneWidget);
      expect(find.text('FOTOS DE LA FACTURA'), findsOneWidget, reason: 'MiniEtiqueta va en mayúsculas');
    });

    testWidgets('«Lo que ha pasado» va del primer paso al último, como llega', (tester) async {
      telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleJson(historial: [
            {'label': 'Solicitada', 'quien': 'Ana Pérez', 'cuando': '27/10 10:48', 'notas': '', 'fotos': []},
            {'label': 'Aprobada', 'quien': 'Luis Gerente', 'cuando': '27/10 11:05', 'notas': '', 'fotos': []},
          ]))));
      await abrirHoja(tester, api, filaJson());
      final ultimo = find.text('Aprobada · Luis Gerente');
      await tester.scrollUntilVisible(ultimo, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.getTopLeft(find.text('Solicitada · Ana Pérez')).dy, lessThan(tester.getTopLeft(ultimo).dy));
    });

    /// La cámara de quien autoriza, abierta desde un botón: lo que devuelve al cerrarse queda en la lista.
    Future<List<QuienAutoriza?>> abrirRostro(WidgetTester tester, Api api) async {
      final vuelta = <QuienAutoriza?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => vuelta.add(await identificarQuienAutoriza(c, api: api, devolucionId: 31)),
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return vuelta;
    }

    testWidgets('el rostro: tres capturas y la foto van al servidor, y vuelve quien autoriza', (tester) async {
      final descriptor = List<double>.generate(128, (i) => i / 1000);
      final motor = _MotorFalso(descriptor);
      motorDeRostrosDePrueba = (_) => motor;
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        enviados.add(r);
        return respuestaJson({
          'success': 1,
          'token': 'tok-9',
          'nombre': 'Luis Gómez',
          'cargo': 'Almacenista',
          'foto': 'https://sistema.grupohmvenezuela.com/uploads/devoluciones_autoriza/a.jpg',
          'vence_min': 20,
          'msg': 'Autoriza Luis Gómez (Almacenista).',
        });
      }));
      final vuelta = await abrirRostro(tester, api);
      expect(find.text('Quién autoriza en almacén'), findsOneWidget);

      await tester.tap(find.text('Tomar ahora'));
      await tester.pump();
      expect(find.text('Quieto… 1 de 3'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(motor.tomadas, 3, reason: 'la primera al tocar y las otras dos solas, cada 300 ms');
      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/devoluciones/31/rostro'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains(jsonEncode([descriptor, descriptor, descriptor])));
      expect(cuerpo, contains('name="foto"; filename="rostro.jpg"'));
      final q = vuelta.single;
      expect(q?.token, 'tok-9');
      expect(q?.nombre, 'Luis Gómez');
      expect(q?.cargo, 'Almacenista');
      expect(q?.foto, isNotNull, reason: 'la foto en memoria, para verla sin bajarla');
    });

    testWidgets('el rostro no reconocido dice por qué y espera a «Probar otra vez»', (tester) async {
      final motor = _MotorFalso(List<double>.filled(128, 0.2));
      motorDeRostrosDePrueba = (_) => motor;
      var enviados = 0;
      final api = Api(cliente: MockClient((r) async {
        enviados++;
        return respuestaJson({'success': 0, 'msg': 'No se reconoce el rostro. Quien autoriza tiene que estar registrado en Biometría de RRHH.'});
      }));
      await abrirRostro(tester, api);

      await tester.tap(find.text('Tomar ahora'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(enviados, 1);
      expect(find.text('No se reconoce el rostro. Quien autoriza tiene que estar registrado en Biometría de RRHH.'), findsOneWidget);
      expect(find.byKey(const ValueKey('rostro-otra-vez')), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(motor.tomadas, 3, reason: 'no repite solo: el servidor frena tras 8 fallos');

      await tester.tap(find.byKey(const ValueKey('rostro-otra-vez')));
      await tester.pumpAndSettle();
      expect(motor.reanudado, 1);
      expect(find.text('Tomar ahora'), findsOneWidget);
    });

    testWidgets('como el terminal de asistencia: si tal cual no reconoce, prueba una vez en espejo', (tester) async {
      final descriptor = List<double>.filled(128, 0.1);
      final espejo = List<double>.filled(128, 0.3);
      final motor = _MotorFalso(descriptor, espejo: espejo);
      motorDeRostrosDePrueba = (_) => motor;
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        enviados.add(r);
        if (enviados.length == 1) {
          return respuestaJson({'success': 0, 'msg': 'No se reconoce el rostro. Quien autoriza tiene que estar registrado en Biometría de RRHH.'});
        }
        return respuestaJson({'success': 1, 'token': 'tok-e', 'nombre': 'Ana Ruiz', 'cargo': '', 'foto': null});
      }));
      final vuelta = await abrirRostro(tester, api);

      await tester.tap(find.text('Tomar ahora'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(motor.espejosPedidos, 3, reason: 'el espejo de cada captura, antes de la siguiente');
      expect(enviados, hasLength(2));
      String cuerpo(http.Request r) => utf8.decode(r.bodyBytes, allowMalformed: true);
      expect(cuerpo(enviados[0]), contains(jsonEncode([descriptor, descriptor, descriptor])));
      expect(cuerpo(enviados[1]), contains(jsonEncode([espejo, espejo, espejo])));
      expect(vuelta.single?.token, 'tok-e');
    });
  });

  testWidgets('un reembolso con accion desembolsar muestra «Procesar reembolso» y «Desembolsar en el sistema»', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      return respuestaJson({
        'success': true,
        'id': 99,
        'folio': 'Reembolso #99',
        'tipo': 'reembolso',
        'estado': 'aprobada',
        'estado_label': 'Aprobada',
        'cliente': 'STEFANY CARVAJAL',
        'monto': 10.0,
        'acciones': ['desembolsar', 'rechazar', 'anular'],
        'url': 'https://sistema.grupohmvenezuela.com/return-requests/99',
        'lineas': [],
        'factura_info': {'numero': '130163', 'fecha': '28/11/2026', 'total': 10.0},
        'historial': [],
      });
    }));

    await tester.pumpWidget(MaterialApp(
      home: ProcesoDevolucionPantalla(
        api: api,
        devolucion: {'id': 99, 'folio': 'Reembolso #99', 'acciones': ['desembolsar', 'rechazar', 'anular']},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Procesar reembolso · #99'), findsOneWidget);
    expect(find.text('💳 Desembolsar en el sistema ↗'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);
  });

  testWidgets('muestra aviso cuando la mercancía sigue en ruta con el chofer y etiquetas de reembolso por autorizar', (tester) async {
    telefonoAlto(tester);
    final apiRuta = Api(cliente: MockClient((_) async => respuestaJson({
          ...detalleJson(acciones: const []),
          'en_ruta_chofer': {
            'parada_id': 12,
            'ruta_id': 5,
            'ruta_estado': 'en_ruta',
            'pedido_id': 88,
            'pedido_folio': 'PED-0088',
            'chofer_id': 4,
            'chofer': 'Carlos Gómez',
            'cargada_en_calle': true,
          },
        })));
    await tester.pumpWidget(MaterialApp(
      home: ProcesoDevolucionPantalla(
        key: const ValueKey('ruta_31'),
        api: apiRuta,
        devolucion: {'id': 31, 'folio': 'Devolución #31', 'acciones': const []},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('🚚 En ruta con Carlos Gómez'), findsOneWidget);
    expect(find.textContaining('PED-0088 sigue cargada en calle'), findsOneWidget);
    expect(find.textContaining('Lo hace dirección'), findsNothing);

    final apiReemb = Api(cliente: MockClient((_) async => respuestaJson({
          ...detalleJson(tipo: 'reembolso', acciones: const ['aprobar', 'rechazar']),
          'tipo_label': 'Reembolso',
          'estado': 'por_autorizar',
          'estado_label': 'Por autorizar en tienda',
          'metodo_reembolso': 'Pago móvil',
          'datos_bancarios': '0414-1234567 · V-12345678 · Banesco',
        })));
    await tester.pumpWidget(MaterialApp(
      home: ProcesoDevolucionPantalla(
        key: const ValueKey('reemb_31'),
        api: apiReemb,
        devolucion: {'id': 31, 'folio': 'Reembolso #31', 'tipo': 'reembolso', 'acciones': const ['aprobar', 'rechazar']},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('📝 Motivo del reembolso'), findsOneWidget);
    expect(find.text('💸 Es un reembolso'), findsOneWidget);
    expect(find.text('Método: Pago móvil'), findsOneWidget);
    expect(find.text('Beneficiario: 0414-1234567 · V-12345678 · Banesco'), findsOneWidget);
    expect(find.text('Lo que se reembolsa'), findsOneWidget);
    expect(find.text('✓ Autorizar por tienda'), findsOneWidget);
  });

  testWidgets('en tienda (es_de_tienda=true) verificar muestra textos y rostro de tienda', (tester) async {
    telefonoAlto(tester);
    final filaTienda = {
      ...filaJson(acciones: const ['verificar', 'rechazar']),
      'es_de_tienda': true,
    };
    final devTienda = {
      ...devJson(),
      'vistas': [
        {'clave': 'verificar', 'nombre': 'Por verificar', 'hecho': false},
        {'clave': 'hechas', 'nombre': 'Hechas', 'hecho': true},
      ],
      'conteos': {'verificar': 1, 'hechas': 0},
      'mias': {'verificar': 1},
    };
    final inicioTienda = {
      ...inicioJson(),
      'devoluciones': devTienda,
    };
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/31')) {
          return respuestaJson({
            ...detalleJson(
              acciones: const ['verificar', 'rechazar'],
              nuevo: true,
              rostro: true,
              historial: [
                {
                  'label': 'Verificada',
                  'quien': 'Tienda',
                  'cuando': '05/12 10:00',
                  'notas': '',
                  'fotos': const [],
                  'autoriza': {'nombre': 'María Pérez', 'cargo': 'Encargada', 'foto': null},
                },
              ],
            ),
            'es_de_tienda': true,
          });
        }
        return respuestaJson(listaJson(fila: filaTienda));
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProcesoDevolucionesPantalla(api: api, dev: devTienda, inicio: inicioTienda),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('📦 Verificar en tienda'), findsOneWidget);
    await tester.tap(find.text('📦 Verificar en tienda'));
    await tester.pumpAndSettle();

    expect(find.text('Verificar mercancía en tienda · #31'), findsOneWidget);
    expect(find.text('👤 Quién verifica en tienda'), findsOneWidget);
    expect(find.text('✓ Verificada por tienda'), findsOneWidget);
    expect(find.text('Verificó en tienda'), findsOneWidget);
  });
}
