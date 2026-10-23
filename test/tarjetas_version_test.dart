import 'dart:convert';
import 'dart:typed_data';

import 'package:chat_ghm/api/actualizador.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/novedades.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/ui/tarjeta_version.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Un `assets/novedades.json` de mentira.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.texto);

  final String texto;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(Uint8List.fromList(utf8.encode(texto)));
}

final _historial = _Bundle(jsonEncode([
  {
    'version': '0.7.0',
    'build': 9,
    'novedades': [
      {'emoji': '🧾', 'titulo': 'Vender desde el chat', 'texto': 'Cobra en dólares y en bolívares.'},
    ],
  },
  {
    'version': '0.6.0',
    'build': 8,
    'novedades': [
      {'emoji': '🛒', 'titulo': 'Pedidos'},
    ],
  },
  {
    'version': '0.8.0',
    'build': 10,
    'novedades': [
      {'emoji': '🚀', 'titulo': 'De una versión que todavía no está instalada'},
    ],
  },
]));

VersionPublicada _version({bool obligatoria = false}) => VersionPublicada(
      version: '0.8.0',
      build: buildApp + 1,
      notas: '🧾 Vender desde el chat — Cobra en dólares y en bolívares\n- Arreglos varios',
      obligatoria: obligatoria,
      tamanio: 50 * 1024 * 1024,
    );

Future<void> _abrir(WidgetTester tester, Future<void> Function(BuildContext) abrir) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => abrir(context), child: const Text('abrir')))),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  test('cada línea de las notas es una novedad: «emoji Título — texto»', () {
    final n = Novedad.deLinea('🧾 Vender desde el chat — Cobra en \$ y en Bs')!;
    expect([n.emoji, n.titulo, n.texto], ['🧾', 'Vender desde el chat', 'Cobra en \$ y en Bs']);
    final sin = Novedad.deLinea('- Arreglos varios')!;
    expect([sin.emoji, sin.titulo, sin.texto], ['✨', 'Arreglos varios', ''], reason: 'sin emoji, ✨; sin «—», todo es el título');
    final dos = Novedad.deLinea('Pedidos: más rápidos')!;
    expect([dos.titulo, dos.texto], ['Pedidos', 'más rápidos']);
    expect(Novedad.deLinea('   '), isNull);
    expect(_version().novedades.map((x) => x.titulo), ['Vender desde el chat', 'Arreglos varios']);
  });

  test('las novedades salen una sola vez tras actualizar, y nunca recién instalada', () async {
    final nueva = AlmacenEnMemoria();
    expect(await Novedades.pendientes(nueva, bundle: _historial, build: 9), isEmpty, reason: 'recién instalada');
    expect(nueva.datos[Novedades.claveVisto], '9');

    final vieja = AlmacenEnMemoria()..datos[Novedades.claveVisto] = '8';
    final p = await Novedades.pendientes(vieja, bundle: _historial, build: 9);
    expect(p.map((e) => e.version), ['0.7.0'], reason: 'ni la que ya tenía ni una más nueva que la instalada');
    expect(await Novedades.pendientes(vieja, bundle: _historial, build: 9), isEmpty, reason: 'la segunda vez, nada');

    // La 0.6.0 no anotaba la compilación, pero sí el día que buscó versión.
    final de06 = AlmacenEnMemoria()..datos['version_revisada'] = '2026-10-22';
    expect((await Novedades.pendientes(de06, bundle: _historial, build: 9)).map((e) => e.build), [9]);

    // Si se saltó versiones, salen todas, la más nueva primero.
    final saltada = AlmacenEnMemoria()..datos[Novedades.claveVisto] = '7';
    expect((await Novedades.pendientes(saltada, bundle: _historial, build: 9)).map((e) => e.build), [9, 8]);
  });

  test('el archivo de la app tiene las novedades de la versión instalada', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final e = await Novedades.deEstaVersion();
    expect(e, isNotNull, reason: 'assets/novedades.json lleva una entrada con build $buildApp');
    expect(e!.version, versionApp);
    expect(e.novedades, isNotEmpty);
  });

  testWidgets('la tarjeta de la versión nueva: lo que trae, «Actualizar ahora» y «Más tarde» la aplaza', (tester) async {
    final local = AlmacenEnMemoria();
    final a = Actualizador(Api(cliente: MockClient((_) async => respuestaJson({}))), local: local);
    await _abrir(tester, (c) => mostrarActualizacion(c, a, _version()));

    expect(find.text('NUEVA VERSIÓN'), findsOneWidget);
    expect(find.text('GHM Chat 0.8.0'), findsOneWidget);
    expect(find.text('Tienes la $versionApp · 50,0 MB'), findsOneWidget);
    expect(find.text('Vender desde el chat'), findsOneWidget);
    expect(find.text('Cobra en dólares y en bolívares'), findsOneWidget);
    expect(find.text('Arreglos varios'), findsOneWidget);
    expect(find.text('Actualizar ahora'), findsOneWidget);

    await tester.tap(find.text('Más tarde'));
    await tester.pumpAndSettle();
    expect(find.text('GHM Chat 0.8.0'), findsNothing);
    expect(local.datos['version_aplazada'], startsWith('${buildApp + 1}|'));
  });

  testWidgets('la obligatoria no se cierra, y sin el permiso de Android explica y abre el ajuste', (tester) async {
    final llamadas = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ghm.chat/instalar'), (m) async {
      llamadas.add(m.method);
      return m.method == 'puede' ? false : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ghm.chat/instalar'), null));
    final a = Actualizador(Api(cliente: MockClient((_) async => respuestaJson({}))), local: AlmacenEnMemoria());
    await _abrir(tester, (c) => mostrarActualizacion(c, a, _version(obligatoria: true)));

    expect(find.text('ACTUALIZACIÓN NECESARIA'), findsOneWidget);
    expect(find.text('Más tarde'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('GHM Chat 0.8.0'), findsOneWidget, reason: 'tocar fuera no la cierra');

    await tester.tap(find.text('Actualizar ahora'));
    await tester.pumpAndSettle();
    expect(find.text('Falta un permiso'), findsOneWidget);
    await tester.tap(find.text('Abrir el ajuste'));
    await tester.pumpAndSettle();
    expect(llamadas, ['puede', 'ajustes']);
  });

  testWidgets('«Esto es lo nuevo» tras actualizar, con las versiones saltadas', (tester) async {
    // Hechas aquí y no leídas de [_historial]: su lectura quedó guardada en una prueba anterior, fuera del reloj
    // falso de las pruebas de pantalla, y esperarla aquí no termina nunca.
    final pendientes = [
      EntradaNovedades.desdeJson({
        'version': '0.7.0',
        'build': 9,
        'novedades': [
          {'emoji': '🧾', 'titulo': 'Vender desde el chat', 'texto': 'Cobra en dólares y en bolívares.'},
        ],
      }),
      EntradaNovedades.desdeJson({
        'version': '0.6.0',
        'build': 8,
        'novedades': [
          {'emoji': '🛒', 'titulo': 'Pedidos'},
        ],
      }),
    ];
    await _abrir(tester, (c) => mostrarNovedades(c, pendientes, conAnimacion: false));

    expect(find.text('ACTUALIZADA'), findsOneWidget);
    expect(find.text('¡Ya tienes la 0.7.0!'), findsOneWidget);
    expect(find.text('VERSIÓN 0.7.0'), findsOneWidget);
    expect(find.text('VERSIÓN 0.6.0'), findsOneWidget);
    expect(find.text('Vender desde el chat'), findsOneWidget);
    expect(find.text('Pedidos'), findsOneWidget);

    await tester.tap(find.text('¡A usarla!'));
    await tester.pumpAndSettle();
    expect(find.text('¡Ya tienes la 0.7.0!'), findsNothing);
  });
}
