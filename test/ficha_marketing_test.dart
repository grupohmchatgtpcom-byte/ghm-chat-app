import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/marketing.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/marketing.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/ficha_marketing.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

FichaAccion _fichaMarketing({
  List<String> tipos = const ['TASA', 'IG'],
  String fechaPublicar = '2026-11-25',
  String texto = 'Combo lubricantes 20W50 listo para publicar.',
  List<Map<String, dynamic>> archivos = const [
    {'id': 'drive_img_1', 'nombre': 'post_combo.png', 'mime': 'image/png', 'tipo': 'IG'},
  ],
}) {
  return FichaAccion.fromJson({
    'clave': 'marketing',
    'entidad_tipo': 'marketing',
    'entidad_id': 42,
    'estado': 'pendiente',
    'snapshot': {
      'publicacion_id': 42,
      'tipos': tipos,
      'fecha_publicar': fechaPublicar,
      'texto': texto,
      'archivos': archivos,
      'push': '📣 Material de marketing: TASA, IG',
      'descripcion': '📣 Material de marketing: TASA, IG',
      'usuario_nombre': 'Henry Maurera',
      'fecha': '25/11/2026 09:30 AM',
    },
  });
}

Api _apiFalsa() => Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/marketing/inicio') || r.url.path.endsWith('/mi-panel/marketing')) {
        return respuestaJson({'ok': true, 'hoy': '2026-11-25', 'tipos': [], 'pagina': 1, 'hay_mas': false, 'total': 0, 'publicaciones': []});
      }
      return respuestaJson({'ok': true});
    }));

void main() {
  test('tipoDeFicha, tituloDe, citaDeFicha y ArchivoMarketing reconocen marketing editorial', () {
    final f = _fichaMarketing();
    expect(tipoDeFicha(f), TipoFicha.marketing);
    expect(FichaAccion.tituloDe('marketing'), 'Material de marketing');
    expect(citaDeFicha(jsonEncode({'formato': 'marketing'})), '📋 Material de marketing');
    expect(citaDeFicha(jsonEncode({'formato': 'marketing', 'descripcion': 'Combo noviembre'})), '📋 Combo noviembre');

    final arch = ArchivoMarketing.fromJson({'id': 'abc 123', 'nombre': 'banner.png', 'mime': 'image/png'});
    expect(arch.descarga, 'https://drive.google.com/uc?export=download&id=abc%20123');
    expect(arch.miniatura, 'https://drive.google.com/thumbnail?id=abc%20123&sz=w400');
    expect(arch.esVisual, isTrue);

    final comprimido = ArchivoMarketing.fromJson({
      'id': 'drive_img_local',
      'nombre': '04_Lubricantes.png',
      'mime': 'image/png',
      'archivo_local': '20261125_ab12.jpg',
    });
    expect(comprimido.archivoLocal, '20261125_ab12.jpg');
    expect(comprimido.descarga, '$servidor/uploads/marketing/20261125_ab12.jpg');

    final pdf = ArchivoMarketing.fromJson({'id': 'pdf1', 'nombre': 'brochure.pdf', 'mime': 'application/pdf'});
    expect(pdf.esVisual, isFalse);

    expect(urlVerDrive('abc 123'), 'https://drive.google.com/file/d/abc%20123/view');
    expect(urlMiniaturaDrive('abc 123', tamano: 'w1000'), 'https://drive.google.com/thumbnail?id=abc%20123&sz=w1000');
    expect(fechaPublicarDMY('2026-11-25'), '25/11/2026');
  });

  testWidgets('TarjetaMarketing editorial con 1 imagen: vista previa, copia con estado Copiado, descarga local, visor y abrir pantalla', (tester) async {
    final esperaOriginal = esperaReintentoMiniaturaMarketing;
    final descargasOriginal = abrirDescargaFichaDePrueba;
    final esperaCopiadoOriginal = esperaEstadoCopiadoMarketing;
    final delaysPedidos = <int>[];
    final urisAbiertas = <Uri>[];
    String? copiado;

    esperaReintentoMiniaturaMarketing = (intento) {
      delaysPedidos.add(intento);
      return const Duration(milliseconds: 20);
    };
    esperaEstadoCopiadoMarketing = const Duration(milliseconds: 40);
    abrirDescargaFichaDePrueba = (uri) async {
      urisAbiertas.add(uri);
      return true;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiado = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      esperaReintentoMiniaturaMarketing = esperaOriginal;
      abrirDescargaFichaDePrueba = descargasOriginal;
      esperaEstadoCopiadoMarketing = esperaCopiadoOriginal;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final f = _fichaMarketing(
      archivos: const [
        {
          'id': 'drive_img_1',
          'nombre': 'post_combo.png',
          'mime': 'image/png',
          'tipo': 'TASA',
          'archivo_local': '20261125_combo.jpg',
        },
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: f,
              contexto: ContextoFicha(api: _apiFalsa(), mensajeId: 901, conv: 10),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Material de marketing'), findsOneWidget);
    expect(find.text('TASA'), findsOneWidget);
    expect(find.text('IG'), findsOneWidget);
    expect(find.text('Publicar 25/11/2026'), findsOneWidget);
    expect(find.text('Combo lubricantes 20W50 listo para publicar.'), findsOneWidget);
    expect(find.text('post_combo.png'), findsWidgets);
    expect(find.text('Henry Maurera · 25/11/2026 09:30 AM'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mkt_btn_copiar')));
    await tester.pump();
    expect(copiado, 'Combo lubricantes 20W50 listo para publicar.');
    expect(find.text('Copiado'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Copiar texto'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mkt_btn_descargar')));
    await tester.pump();
    expect(urisAbiertas, [Uri.parse('$servidor/uploads/marketing/20261125_combo.jpg')]);

    // La carga de red en tests falla y dispara 2 reintentos antes de dejar el respaldo con el nombre del archivo.
    await tester.pumpAndSettle(const Duration(milliseconds: 30));
    expect(delaysPedidos, containsAll([1, 2]));
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);

    // Tocar la imagen protagonista abre el visor nativo a pantalla completa.
    await tester.tap(find.byKey(const ValueKey('mkt_hero_drive_img_1')));
    await tester.pumpAndSettle();
    expect(find.byType(VisorImagenes), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Abrir Material de marketing'));
    await tester.pumpAndSettle();
    expect(find.byType(MarketingPantalla), findsOneWidget);
  });

  testWidgets('TarjetaMarketing con múltiples visuales y PDF muestra cuadrícula, badge, documentos y abre video en Drive', (tester) async {
    final descargasOriginal = abrirDescargaFichaDePrueba;
    final esperaOriginal = esperaReintentoMiniaturaMarketing;
    final urisAbiertas = <Uri>[];
    esperaReintentoMiniaturaMarketing = (_) => const Duration(milliseconds: 10);
    abrirDescargaFichaDePrueba = (uri) async {
      urisAbiertas.add(uri);
      return true;
    };
    addTearDown(() {
      abrirDescargaFichaDePrueba = descargasOriginal;
      esperaReintentoMiniaturaMarketing = esperaOriginal;
    });

    final f = _fichaMarketing(
      archivos: const [
        {'id': 'img_1', 'nombre': 'banner_1.jpg', 'mime': 'image/jpeg', 'tipo': 'IG'},
        {'id': 'vid_2', 'nombre': 'reel_2.mp4', 'mime': 'video/mp4', 'tipo': 'REELS'},
        {'id': 'pdf_3', 'nombre': 'catalogo_promo.pdf', 'mime': 'application/pdf', 'tipo': 'OTRO'},
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: f,
              contexto: ContextoFicha(api: _apiFalsa(), mensajeId: 902, conv: 10),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 30));

    expect(find.text('2 archivos'), findsOneWidget);
    expect(find.text('catalogo_promo.pdf'), findsOneWidget);
    expect(find.text('Bajar'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('mkt_grid_dl_vid_2')));
    await tester.tap(find.byKey(const ValueKey('mkt_grid_dl_vid_2')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('mkt_doc_dl_pdf_3')));
    await tester.tap(find.byKey(const ValueKey('mkt_doc_dl_pdf_3')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('mkt_grid_item_vid_2')));
    await tester.tap(find.byKey(const ValueKey('mkt_grid_item_vid_2')));
    await tester.pump();

    expect(urisAbiertas, [
      Uri.parse('https://drive.google.com/uc?export=download&id=vid_2'),
      Uri.parse('https://drive.google.com/uc?export=download&id=pdf_3'),
      Uri.parse('https://drive.google.com/file/d/vid_2/view'),
    ]);
  });

  testWidgets('TarjetaMarketing con 1 solo video muestra la insignia Video en el hero', (tester) async {
    final esperaOriginal = esperaReintentoMiniaturaMarketing;
    esperaReintentoMiniaturaMarketing = (_) => const Duration(milliseconds: 10);
    addTearDown(() => esperaReintentoMiniaturaMarketing = esperaOriginal);

    final f = _fichaMarketing(
      archivos: const [
        {'id': 'vid_solo', 'nombre': 'promo.mp4', 'mime': 'video/mp4', 'tipo': 'REELS'},
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: f,
              contexto: ContextoFicha(api: _apiFalsa(), mensajeId: 903, conv: 10),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 30));

    expect(find.text('Video'), findsOneWidget);
  });
}
