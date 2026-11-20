import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/marketing.dart';
import 'package:chat_ghm/pantallas/marketing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Material de marketing» de Mi panel (app 0.9.45, 20 nov 2026; el servidor en 74b117c1, `Api\MarketingAppController`, que
// lee el módulo de David): solo ver y descargar. La descarga y la miniatura van directo a Google Drive, y al bajar de Drive
// para compartir NO se manda el token del chat.

const _drive = 'https://drive.google.com/uc?export=download&id=';

Map<String, dynamic> archivoJson(String id, {String tipo = 'REELS', String mime = 'video/mp4', int tamano = 5242880}) => {
      'id': id,
      'nombre': 'archivo-$id.${mime.startsWith('video') ? 'mp4' : 'jpg'}',
      'mime': mime,
      'tamano': tamano,
      'tipo': tipo,
      'descarga': '$_drive$id',
      'miniatura': 'https://drive.google.com/thumbnail?id=$id&sz=w400',
    };

Map<String, dynamic> paginaJson({List<Map<String, dynamic>>? publicaciones, int pagina = 1, bool hayMas = false, int? total}) {
  final pubs = publicaciones ??
      [
        {
          'id': 31,
          'ubicacion': 'Todas las tiendas',
          'texto': '🔥 Aceite 20W50 al mejor precio\nVen por el tuyo',
          'fecha_publicar': '2026-11-20',
          'creada_en': '2026-11-19T16:00:00-04:00',
          'archivos': [archivoJson('v1'), archivoJson('f1', tipo: 'FLYERS', mime: 'image/jpeg', tamano: 830000)],
        },
        {
          'id': 30,
          'ubicacion': 'GHM Maturín',
          'texto': '',
          'fecha_publicar': '2026-11-21',
          'creada_en': '2026-11-18T10:00:00-04:00',
          'archivos': [archivoJson('t1', tipo: 'TASA', mime: 'image/png', tamano: 0)],
        },
      ];
  return {
    'ok': true,
    'tipos': ['REELS', 'PUBLICIDAD', 'TASA', 'CARRUSEL', 'FLYERS', 'OTRO'],
    'pagina': pagina,
    'hay_mas': hayMas,
    'total': total ?? pubs.length,
    'hoy': '2026-11-20',
    'publicaciones': pubs,
  };
}

void telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4800);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  group('Lo que manda el servidor', () {
    test('se lee como viene', () {
      final d = PaginaMarketing.fromJson(paginaJson(hayMas: true, total: 25));
      expect(d.hoy, '2026-11-20');
      expect(d.hayMas, isTrue);
      expect(d.total, 25);
      expect(d.tipos, hasLength(6));
      final p = d.publicaciones.first;
      expect(p.tipos, ['REELS', 'FLYERS'], reason: 'los de sus archivos, sin repetir');
      expect(p.archivos.first.esVideo, isTrue);
      expect(p.archivos.first.descarga, '${_drive}v1');
      expect(d.publicaciones.last.ubicacion, 'GHM Maturín');
    });

    test('cuándo se publica, el tamaño y el nombre del tipo, como la web', () {
      expect(cuandoPublicar('2026-11-20', '2026-11-20'), 'Para hoy');
      expect(cuandoPublicar('2026-11-21', '2026-11-20'), 'Publicar sáb 21 nov');
      expect(cuandoPublicar('2027-01-04', '2026-11-20'), 'Publicar lun 4 ene 2027');
      expect(cuandoPublicar('', '2026-11-20'), '');
      expect(tamanoMarketing(5242880), '5,0 MB');
      expect(tamanoMarketing(830000), '811 KB');
      expect(tamanoMarketing(0), '');
      expect(nombreTipoMarketing('PUBLICIDAD'), 'Publicidad');
      expect(fechaCortaMarketing('2026-11-02'), '2/11');
    });
  });

  group('La pantalla', () {
    late List<http.Request> pedidos;

    Api apiCon({Map<String, dynamic> Function(http.Request r)? datos, int status = 200}) {
      pedidos = [];
      return Api(cliente: MockClient((r) async {
        pedidos.add(r);
        return respuestaJson(datos?.call(r) ?? paginaJson(), status);
      }));
    }

    Future<void> abrir(WidgetTester tester, Api api) async {
      telefonoAlto(tester);
      await tester.pumpWidget(MaterialApp(home: MarketingPantalla(api: api)));
      await tester.pumpAndSettle();
    }

    tearDown(() {
      abrirDescargaDePrueba = null;
      compartirMarketingDePrueba = null;
      clienteDriveDePrueba = null;
    });

    testWidgets('cada publicación: cuándo («Para hoy» resalta), los tipos, la tienda, el texto y sus archivos', (tester) async {
      await abrir(tester, apiCon());
      expect(pedidos.single.url.path, endsWith('/mi-panel/marketing'));
      expect(find.text('2 publicaciones'), findsOneWidget);
      expect(find.byKey(const ValueKey('mk_para_hoy')), findsOneWidget);
      expect(find.text('Para hoy'), findsOneWidget);
      expect(find.text('Publicar sáb 21 nov'), findsOneWidget);
      expect(find.text('Reels'), findsNWidgets(2), reason: 'el chip del filtro y la etiqueta de la publicación');
      expect(find.text('Todas las tiendas'), findsOneWidget);
      expect(find.text('GHM Maturín'), findsOneWidget);
      expect(find.text('🔥 Aceite 20W50 al mejor precio\nVen por el tuyo'), findsOneWidget);
      expect(find.byKey(const ValueKey('mk_copiar_30')), findsNothing, reason: 'sin texto no hay nada que copiar');
      for (final id in ['v1', 'f1', 't1']) {
        expect(find.byKey(ValueKey('mk_archivo_$id')), findsOneWidget);
      }
      expect(find.text('5,0 MB'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget, reason: 'el video lleva su ▶');
    });

    testWidgets('los tipos filtran en el servidor, y «Ver más» suma la página siguiente', (tester) async {
      await abrir(tester, apiCon(datos: (r) {
        final pag = int.tryParse(r.url.queryParameters['page'] ?? '') ?? 1;
        if (pag == 2) {
          return paginaJson(pagina: 2, total: 3, publicaciones: [
            {'id': 12, 'ubicacion': 'GHM Oil', 'texto': 'Más viejo', 'fecha_publicar': '2026-11-10', 'archivos': [archivoJson('o1', tipo: 'OTRO', mime: 'image/jpeg')]},
          ]);
        }
        return paginaJson(hayMas: true, total: 3);
      }));
      await tester.tap(find.byKey(const ValueKey('mk_mas')));
      await tester.pumpAndSettle();
      expect(pedidos.last.url.queryParameters['page'], '2');
      expect(find.text('Más viejo'), findsOneWidget);
      expect(find.byKey(const ValueKey('mk_pub_31')), findsOneWidget, reason: 'lo de antes se queda');
      expect(find.byKey(const ValueKey('mk_mas')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('mk_tipo_REELS')));
      await tester.pumpAndSettle();
      expect(pedidos.last.url.queryParameters['tipo'], 'REELS');
      expect(pedidos.last.url.queryParameters.containsKey('page'), isFalse, reason: 'un filtro nuevo vuelve a la primera');
    });

    testWidgets('«Copiar texto» lo deja en el portapapeles', (tester) async {
      String? copiado;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (m) async {
        if (m.method == 'Clipboard.setData') copiado = (m.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await abrir(tester, apiCon());
      await tester.tap(find.byKey(const ValueKey('mk_copiar_31')));
      await tester.pumpAndSettle();
      expect(copiado, '🔥 Aceite 20W50 al mejor precio\nVen por el tuyo');
      expect(find.text('Texto copiado: pégalo en la publicación.'), findsOneWidget);
    });

    testWidgets('«Descargar» abre la descarga de Drive, fuera de la app', (tester) async {
      Uri? abierta;
      abrirDescargaDePrueba = (u) async {
        abierta = u;
        return true;
      };
      await abrir(tester, apiCon());
      await tester.tap(find.byKey(const ValueKey('mk_descargar_f1')));
      await tester.pumpAndSettle();
      expect(abierta.toString(), '${_drive}f1');
    });

    group('«Compartir»', () {
      late Directory tmp;

      setUp(() => tmp = Directory.systemTemp.createTempSync('marketing_'));
      tearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows: un archivo que se está cerrando.
        }
      });

      Future<void> esperar(WidgetTester tester, bool Function() listo) async {
        for (var i = 0; i < 100 && !listo(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      void carpetaTemporal(WidgetTester tester) {
        const canal = MethodChannel('plugins.flutter.io/path_provider');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (_) async => tmp.path);
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
      }

      testWidgets('baja el archivo de Drive SIN el token del chat y lo comparte con el texto de su publicación', (tester) async {
        carpetaTemporal(tester);
        final aDrive = <http.Request>[];
        clienteDriveDePrueba = () => MockClient((r) async {
              aDrive.add(r);
              return http.Response.bytes(utf8.encode('JPEG'), 200, headers: {'content-type': 'image/jpeg'});
            });
        File? compartido;
        String? mime;
        String? texto;
        compartirMarketingDePrueba = (f, m, t) async {
          compartido = f;
          mime = m;
          texto = t;
        };
        await abrir(tester, apiCon());
        await tester.tap(find.byKey(const ValueKey('mk_compartir_f1')));
        await esperar(tester, () => compartido != null);
        expect(aDrive.single.url.toString(), '${_drive}f1');
        expect(aDrive.single.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')), reason: 'el token del chat no se le manda a Google');
        expect(compartido!.path, endsWith('archivo-f1.jpg'));
        expect(mime, 'image/jpeg');
        expect(texto, '🔥 Aceite 20W50 al mejor precio\nVen por el tuyo');
        await tester.pumpAndSettle();
      });

      testWidgets('si Drive contesta su página de confirmar (archivo grande), pide usar «Descargar»', (tester) async {
        carpetaTemporal(tester);
        clienteDriveDePrueba = () => MockClient((r) async => http.Response('<html>Google Drive no puede analizar este archivo</html>', 200, headers: {'content-type': 'text/html; charset=utf-8'}));
        var compartio = false;
        compartirMarketingDePrueba = (f, m, t) async => compartio = true;
        await abrir(tester, apiCon());
        await tester.tap(find.byKey(const ValueKey('mk_compartir_v1')));
        await esperar(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
        expect(find.text('Drive no deja bajarlo directo (es muy grande): usa «Descargar» y compártelo desde el teléfono.'), findsOneWidget);
        expect(compartio, isFalse);
        await tester.pumpAndSettle();
      });
    });

    testWidgets('sin publicaciones: el vacío; con filtros, «Quitar filtros»', (tester) async {
      await abrir(tester, apiCon(datos: (r) => paginaJson(publicaciones: [])));
      expect(find.text('Todavía no hay material de marketing'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mk_tipo_REELS')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mk_sin_resultado')), findsOneWidget);
      await tester.tap(find.text('Quitar filtros'));
      await tester.pumpAndSettle();
      expect(pedidos.last.url.queryParameters.containsKey('tipo'), isFalse);
      expect(find.text('Todavía no hay material de marketing'), findsOneWidget);
    });

    testWidgets('sin permiso, el motivo del servidor', (tester) async {
      await abrir(tester, apiCon(datos: (_) => {'ok': false, 'msg': 'Tu rol no ve el material de marketing.'}, status: 403));
      expect(find.byKey(const ValueKey('mk_error')), findsOneWidget);
      expect(find.text('Tu rol no ve el material de marketing.'), findsOneWidget);
    });
  });
}
