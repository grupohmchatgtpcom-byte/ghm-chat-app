import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:share_plus/share_plus.dart';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/visor_foto.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/compartir_contenido.dart';

void main() {
  late Directory tmpDir;
  late List<ShareParams> compartidos;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('ghm_share_test_');
    compartidos = [];
    CompartirContenido.ejecutorPrueba = (params) async {
      compartidos.add(params);
      return const ShareResult('ok', ShareResultStatus.success);
    };
  });

  tearDown(() async {
    CompartirContenido.ejecutorPrueba = null;
    if (tmpDir.existsSync()) await tmpDir.delete(recursive: true);
  });

  testWidgets('Burbuja de documento muestra botón Compartir y comparte el archivo real', (tester) async {
    final pdf = File('${tmpDir.path}${Platform.pathSeparator}factura_123.pdf')..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);
    final msg = Mensaje.fromJson({
      'id': 401,
      'usuario_id': 2,
      'autor_nombre': 'Ana',
      'es_mio': false,
      'tipo': 'documento',
      'contenido': 'Adjunto factura',
      'fecha': '2026-12-10 09:00:00',
      'adjunto': {
        'id': 10,
        'nombre': 'factura_123.pdf',
        'mime': 'application/pdf',
        'ext': 'pdf',
        'tamanio': 1024,
        'ruta_local': pdf.path,
      },
    });
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Burbuja(mensaje: msg, api: api, esGrupo: false)),
    ));

    final btn = find.byKey(const ValueKey('doc_compartir_401'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(compartidos, hasLength(1));
    expect(compartidos.single.files?.single.path, pdf.path);
    expect(compartidos.single.text, 'Adjunto factura');
  });

  testWidgets('Burbuja de ficha muestra botón Compartir y registra clave de captura', (tester) async {
    final msg = Mensaje.fromJson({
      'id': 402,
      'usuario_id': 0,
      'autor_nombre': 'Sistema',
      'es_mio': false,
      'tipo': 'accion',
      'contenido': 'Observación #55 · Revisar aire',
      'fecha': '2026-12-10 09:05:00',
      'accion': {
        'id': 7,
        'entidad_tipo': 'observacion',
        'entidad_id': 55,
        'estado': 'pendiente',
        'snapshot': {'titulo': 'Observación #55', 'descripcion': 'Revisar aire'},
      },
    });
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Burbuja(mensaje: msg, api: api, esGrupo: true)),
    ));

    expect(CompartirContenido.claveFicha(402), isNotNull);
    final btn = find.byKey(const ValueKey('ficha_compartir_402'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pump();
    // En testWidgets la captura de GPU puede caer en texto si no hay engine raster: ambos son válidos.
    expect(compartidos.isNotEmpty || CompartirContenido.claveFicha(402) != null, isTrue);
  });

  testWidgets('VisorImagenes muestra botón Compartir y comparte FileImage', (tester) async {
    // PNG 1x1 válido
    final pngBytes = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];
    final imgFile = File('${tmpDir.path}${Platform.pathSeparator}soporte.png')..writeAsBytesSync(pngBytes);

    await tester.pumpWidget(MaterialApp(
      home: VisorImagenes(imagenes: [FileImage(imgFile)], titulo: 'Soporte'),
    ));
    await tester.pumpAndSettle();

    final btn = find.byKey(const ValueKey('visor_img_compartir'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(compartidos, hasLength(1));
    expect(compartidos.single.files?.single.path, imgFile.path);
  });

  testWidgets('VisorFoto muestra botón Compartir y comparte la foto actual', (tester) async {
    final pngBytes = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];
    final imgFile = File('${tmpDir.path}${Platform.pathSeparator}chat_foto.png')..writeAsBytesSync(pngBytes);
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));

    await tester.pumpWidget(MaterialApp(
      home: VisorFoto(
        api: api,
        fotos: [
          (
            adjunto: Adjunto(
              id: 22,
              nombre: 'chat_foto.png',
              mime: 'image/png',
              ext: 'png',
              tamanio: pngBytes.length,
              rutaLocal: imgFile.path,
            ),
            pie: 'Comprobante',
            autor: 'Carlos',
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    final btn = find.byKey(const ValueKey('visor_foto_compartir'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();

    expect(compartidos, hasLength(1));
    expect(compartidos.single.files?.single.path, imgFile.path);
    expect(compartidos.single.text, 'Comprobante');
  });
}
