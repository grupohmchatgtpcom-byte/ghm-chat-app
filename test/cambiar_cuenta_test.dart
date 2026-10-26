import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/avisos_push.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/cuentas.dart';
import 'package:chat_ghm/pantallas/cuentas.dart';
import 'package:chat_ghm/ui/banda_de_cuenta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// Cambiar de cuenta (26 oct 2026): el Admin entra en la cuenta de otro del negocio, la app es esa persona con su
/// token, y vuelve a la suya con «Volver» o sola cuando el servidor cierra esa sesión. Nada de eso lo saca del teléfono.
void main() {
  const admin = 'ghmc_admin';
  const otra = 'ghmc_otra';

  Map<String, dynamic> arranqueDe(int id, String nombre, {Map<String, dynamic>? cuenta}) => {
        'usuario': {'id': id, 'username': nombre.split(' ').first.toLowerCase(), 'nombre': nombre},
        'perfil': {},
        'permisos': {'admin': id == 1},
        'herramientas_propias': [],
        'servidor': {'zona': 'America/Caracas'},
        if (cuenta != null) 'cuenta': cuenta,
      };

  final arranqueAdmin = arranqueDe(1, 'Marcos Admin', cuenta: {'dispositivo_id': 10, 'principal': true, 'puede_cambiar': true});
  final arranqueAna = arranqueDe(50, 'Ana Pérez', cuenta: {
    'dispositivo_id': 77,
    'principal': false,
    'puede_cambiar': false,
    'suplantada_por': {'id': 1, 'nombre': 'Marcos Admin', 'username': 'marcos', 'foto': null},
  });

  late List<http.Request> pedidas;

  /// El servidor ya cerró la sesión de Ana: 401 `suplantacion` a su token. Se puede encender a mitad de la prueba.
  var cerrada = false;

  tearDown(() {
    cerrada = false;
    AvisosPush.instancia.enOtraCuenta = false;
  });

  (AppEstado, AlmacenFalso) montar() {
    pedidas = [];
    final almacen = AlmacenFalso(admin);
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      final token = (r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
      final ruta = r.url.path;
      if (token == otra && cerrada) {
        return respuestaJson({'ok': false, 'error': 'El administrador cerró esa sesión.', 'motivo': 'suplantacion'}, 401);
      }
      if (ruta.endsWith('/arranque')) return respuestaJson(token == otra ? arranqueAna : arranqueAdmin);
      if (ruta.endsWith('/cuentas/entrar')) {
        return respuestaJson({
          'ok': true,
          'token': otra,
          'dispositivo_id': 77,
          'reutilizada': false,
          'usuario': {'id': 50, 'nombre': 'Ana Pérez', 'username': 'ana', 'foto': null},
          'suplantado_por': {'id': 1, 'nombre': 'Marcos Admin', 'username': 'marcos', 'foto': null},
        });
      }
      if (ruta.endsWith('/cuentas/salir')) return respuestaJson({'ok': true, 'cerradas': [77]});
      if (ruta.endsWith('/cuentas/usuarios')) {
        return respuestaJson({
          'ok': true,
          'usuarios': [
            {'id': 50, 'nombre': 'Ana Pérez', 'username': 'ana', 'foto': null, 'rol': 'VENDEDOR', 'puede': true, 'motivo': ''},
            {'id': 51, 'nombre': 'Luis Gómez', 'username': 'luis', 'foto': null, 'rol': 'ALMACEN', 'puede': false, 'motivo': 'No tiene el chat.'},
          ],
          'hay_mas': false,
          'abiertas': [],
        });
      }
      return respuestaJson({'ok': true});
    }));
    final app = AppEstado(
      api: api,
      almacen: almacen,
      local: AlmacenEnMemoria(),
      archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco en la prueba'))),
    );
    return (app, almacen);
  }

  String? tokenDe(http.Request r) => r.headers['Authorization']?.replaceFirst('Bearer ', '');

  test('el arranque dice si puede cambiar de cuenta y, dentro de otra, quién entró', () {
    final a = Arranque.fromJson(arranqueAdmin);
    expect(a.puedeCambiarCuenta, isTrue);
    expect(a.suplantadaPor, isNull);
    final b = Arranque.fromJson(arranqueAna);
    expect(b.puedeCambiarCuenta, isFalse);
    expect(b.suplantadaPor?.nombre, 'Marcos Admin');
    expect(Arranque.fromJson(arranqueDe(9, 'Sin bloque')).puedeCambiarCuenta, isFalse, reason: 'un servidor de antes');
  });

  test('entrar: la app pasa a ser Ana con SU token; volver cierra esa sesión y es otra vez el Admin', () async {
    final (app, almacen) = montar();
    await app.iniciar();
    expect(app.arranque?.usuarioId, 1);
    final antes = app.generacion;

    expect(await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez')), isNull);
    expect(app.enOtraCuenta, isTrue);
    expect(app.api.token, otra);
    expect(app.arranque?.usuarioId, 50);
    expect(app.generacion, greaterThan(antes), reason: 'la raíz rehace los chats');
    expect(AvisosPush.instancia.enOtraCuenta, isTrue, reason: 'el token de Firebase no sale con el de Ana');
    expect(almacen.token, admin, reason: 'el token del teléfono no se toca');
    expect(jsonDecode(almacen.cuenta!)['token'], otra, reason: 'al abrir la app se vuelve a la cuenta de Ana');
    expect(app.recientes.single.id, 50);
    final entrar = pedidas.firstWhere((r) => r.url.path.endsWith('/cuentas/entrar'));
    expect(tokenDe(entrar), admin);
    expect(entrar.bodyFields['usuario_id'], '50');

    await app.volverAMiCuenta();
    final salir = pedidas.lastWhere((r) => r.url.path.endsWith('/cuentas/salir'));
    expect(tokenDe(salir), otra, reason: 'se cierra con el token de la cuenta de Ana');
    expect(app.enOtraCuenta, isFalse);
    expect(app.api.token, admin);
    expect(app.arranque?.usuarioId, 1);
    expect(almacen.cuenta, isNull);
    expect(AvisosPush.instancia.enOtraCuenta, isFalse);
    expect(app.fase, Fase.lista);
  });

  test('si el servidor cierra la sesión de Ana, la app vuelve sola a la del Admin y dice por qué', () async {
    final (app, almacen) = montar();
    await app.iniciar();
    await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez'));
    cerrada = true;

    // La siguiente petición con el token de Ana recibe el 401 «suplantacion».
    await expectLater(app.api.get('/ajax/conversaciones'), throwsA(isA<ApiError>()));
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(app.enOtraCuenta, isFalse);
    expect(app.api.token, admin);
    expect(app.fase, Fase.lista, reason: 'no saca del teléfono');
    expect(app.avisoCuenta, 'El administrador cerró esa sesión.');
    expect(almacen.token, admin);
    expect(pedidas.where((r) => r.url.path.endsWith('/cuentas/salir')), isEmpty, reason: 'ya estaba cerrada allá');
  });

  test('un 401 que llega tarde con el token viejo no saca al Admin del teléfono', () async {
    final (app, almacen) = montar();
    cerrada = true;
    await app.iniciar();
    // Ana ya no vale en el servidor: con su token todo da 401.
    await expectLater(app.api.getCon(otra, '/ajax/poll'), throwsA(isA<ApiError>().having((e) => e.sesionPerdida, 'sesionPerdida', isTrue)));
    expect(app.fase, Fase.lista);
    expect(almacen.token, admin);
    expect(app.api.token, admin);
  });

  test('al abrir la app dentro de la cuenta de Ana, sigue en ella', () async {
    final (app, almacen) = montar();
    almacen.cuenta = jsonEncode(const CuentaSuplantada(
      token: otra,
      usuario: UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez'),
      dispositivoId: 77,
    ).toJson());
    await app.iniciar();
    expect(app.enOtraCuenta, isTrue);
    expect(app.api.token, otra);
    expect(app.arranque?.usuarioId, 50);
    expect(tokenDe(pedidas.firstWhere((r) => r.url.path.endsWith('/arranque'))), otra);
  });

  test('la lista de cuentas va con el token del teléfono del Admin, también desde dentro de otra', () async {
    final (app, _) = montar();
    await app.iniciar();
    await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez'));
    final l = await app.buscarCuentas('lu');
    expect(l.usuarios.map((u) => u.nombre), ['Ana Pérez', 'Luis Gómez']);
    expect(l.usuarios.last.puede, isFalse);
    expect(l.usuarios.last.motivo, 'No tiene el chat.');
    final pedida = pedidas.lastWhere((r) => r.url.path.endsWith('/cuentas/usuarios'));
    expect(tokenDe(pedida), admin);
    expect(pedida.url.queryParameters['q'], 'lu');
  });

  test('cerrar sesión desde dentro de otra cuenta primero cierra esa y luego el teléfono', () async {
    final (app, almacen) = montar();
    await app.iniciar();
    await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez'));
    await app.cerrarSesion();
    expect(tokenDe(pedidas.firstWhere((r) => r.url.path.endsWith('/cuentas/salir'))), otra);
    expect(tokenDe(pedidas.firstWhere((r) => r.url.path.endsWith('/desvincular'))), admin);
    expect(app.fase, Fase.sinSesion);
    expect(almacen.token, isNull);
    expect(almacen.cuenta, isNull);
  });

  testWidgets('la banda ámbar sale por encima de todo dentro de otra cuenta, y «Cuentas» marca la Principal', (t) async {
    final (app, _) = montar();
    await t.runAsync(() async {
      await app.iniciar();
    });
    Widget pantalla() => ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, hijo) => BandaDeCuenta(child: hijo!),
            home: Scaffold(body: ListView(children: const [BloqueCuentas()])),
          ),
        );
    await t.pumpWidget(pantalla());
    await t.pumpAndSettle();
    expect(find.text('Volver'), findsNothing);
    expect(find.text('@marcos · Principal'), findsOneWidget);
    expect(find.text('Entrar en otra cuenta'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget, reason: 'está en la suya');

    await t.runAsync(() async {
      await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez'));
    });
    await t.pumpAndSettle();
    expect(find.textContaining('Estás en la cuenta de Ana Pérez'), findsOneWidget);
    expect(find.text('Volver'), findsOneWidget);
    expect(find.text('@marcos · Principal'), findsOneWidget, reason: 'la propia sigue arriba, para volver');
    expect(find.text('Ana Pérez'), findsWidgets);
    expect(find.byType(BandaDeCuenta), findsOneWidget);
  });
}
