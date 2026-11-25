import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/marketing.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/marketing.dart';
import 'package:chat_ghm/ui/ficha_marketing.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

FichaAccion _fichaMarketing({
  List<String> tipos = const ['IG', 'WA'],
  String fechaPublicar = '2026-11-25',
  String texto = 'Combo lubricantes 20W50 listo para publicar.',
  List<Map<String, dynamic>> archivos = const [
    {'id': 'drive_img_1', 'nombre': 'post_combo.png', 'mime': 'image/png', 'tipo': 'IG'},
    {'id': 'drive_vid_2', 'nombre': 'reel_combo.mp4', 'mime': 'video/mp4', 'tipo': 'IG'},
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
      'push': 'Material de marketing nuevo',
      'descripcion': 'Publicar hoy',
      'usuario_nombre': 'Henry Maurera',
      'fecha': '25/11/2026 09:30',
    },
  });
}

void main() {
  test('tipoDeFicha, tituloDe, citaDeFicha y ArchivoMarketing reconocen marketing del chat', () {
    final f = _fichaMarketing();
    expect(tipoDeFicha(f), TipoFicha.marketing);
    expect(FichaAccion.tituloDe('marketing'), 'Material de marketing');
    expect(citaDeFicha(jsonEncode({'formato': 'marketing'})), '📋 Material de marketing');
    expect(citaDeFicha(jsonEncode({'formato': 'marketing', 'descripcion': 'Combo noviembre'})), '📋 Combo noviembre');

    final arch = ArchivoMarketing.fromJson({'id': 'abc 123', 'nombre': 'banner.png', 'mime': 'image/png'});
    expect(arch.descarga, 'https://drive.google.com/uc?export=download&id=abc%20123');
    expect(arch.miniatura, 'https://drive.google.com/thumbnail?id=abc%20123&sz=w400');
    expect(fechaPublicarDMY('2026-11-25'), '25/11/2026');
  });

  testWidgets('TarjetaMarketing copia texto, descarga desde Drive, reintenta miniatura y abre Material de marketing', (tester) async {
    final esperaOriginal = esperaReintentoMiniaturaMarketing;
    final descargasOriginal = abrirDescargaFichaDePrueba;
    final delaysPedidos = <int>[];
    final urisDescargadas = <Uri>[];
    String? copiado;

    esperaReintentoMiniaturaMarketing = (intento) {
      delaysPedidos.add(intento);
      return const Duration(milliseconds: 20);
    };
    abrirDescargaFichaDePrueba = (uri) async {
      urisDescargadas.add(uri);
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
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/marketing/inicio')) {
        return respuestaJson({'ok': true, 'hoy': '2026-11-25', 'dias': [], 'publicaciones': []});
      }
      return respuestaJson({'ok': true});
    }));

    final f = _fichaMarketing();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaFicha(
              ficha: f,
              contexto: ContextoFicha(api: api, mensajeId: 901, conv: 10),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Material de marketing · ${nombreTipoMarketing('IG')}, ${nombreTipoMarketing('WA')}'), findsOneWidget);
    expect(find.text('Publicar: 25/11/2026'), findsOneWidget);
    expect(find.text('Combo lubricantes 20W50 listo para publicar.'), findsOneWidget);
    expect(find.text('post_combo.png'), findsOneWidget);
    expect(find.text('reel_combo.mp4'), findsOneWidget);
    expect(find.text('Henry Maurera · 25/11/2026 09:30'), findsOneWidget);

    await tester.tap(find.text('Copiar texto'));
    await tester.pump();
    expect(copiado, 'Combo lubricantes 20W50 listo para publicar.');

    await tester.tap(find.text('Descargar').first);
    await tester.pump();
    expect(urisDescargadas, [Uri.parse('https://drive.google.com/uc?export=download&id=drive_img_1')]);

    // La carga de red en tests falla y dispara 2 reintentos antes de dejar el icono de respaldo.
    await tester.pumpAndSettle(const Duration(milliseconds: 30));
    expect(delaysPedidos, containsAll([1, 2]));
    expect(find.text('🖼️'), findsOneWidget);
    expect(find.text('🎬'), findsOneWidget);

    await tester.tap(find.text('Abrir Material de marketing'));
    await tester.pumpAndSettle();
    expect(find.byType(MarketingPantalla), findsOneWidget);
  });
}
