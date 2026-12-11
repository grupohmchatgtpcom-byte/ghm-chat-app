import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/ui/zona_fotos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

/// PNG real de 1x1.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

/// Cabecera ISO-BMFF válida de imagen HEIC (`....ftypheic....`) que `Image.file` en VM no decodifica.
final _heicFake = Uint8List.fromList([
  0x00, 0x00, 0x00, 0x18,
  0x66, 0x74, 0x79, 0x70, // ftyp
  0x68, 0x65, 0x69, 0x63, // heic
  0x00, 0x00, 0x00, 0x00,
  0x6D, 0x69, 0x66, 0x31, // mif1
  0x68, 0x65, 0x69, 0x63, // heic
]);

void main() {
  late Directory tmpPicker;

  setUp(() {
    tmpPicker = Directory.systemTemp.createTempSync('picker_heic_test');
  });

  tearDown(() {
    galeriaDePrueba = null;
    if (tmpPicker.existsSync()) tmpPicker.deleteSync(recursive: true);
  });

  testWidgets('ZonaFotos materializa fotos de galería (PNG + HEIC), muestra fallback limpio y Api sube con MIME real', (tester) async {
    final origPng = File('${tmpPicker.path}/IMG_001.png')..writeAsBytesSync(_png);
    final origHeic = File('${tmpPicker.path}/IMG_002.heic')..writeAsBytesSync(_heicFake);

    galeriaDePrueba = (libres) async => [XFile(origPng.path), XFile(origHeic.path)];

    final lista = <File>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ZonaFotos(
            clave: 'productos',
            titulo: 'Productos',
            lista: lista,
            max: 20,
            alCambiar: () => setState(() {}),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('galeria-productos')));
    for (var i = 0; i < 100 && lista.length < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(lista, hasLength(2));
    // Simular que Android Photo Picker borra o revoca sus archivos temporales inmediatamente después.
    origPng.deleteSync();
    origHeic.deleteSync();

    // Las copias en staging de ZonaFotos siguen existiendo y son legibles.
    expect(lista[0].existsSync(), isTrue);
    expect(lista[1].existsSync(), isTrue);
    expect(lista[1].path, endsWith('.heic'));

    // La miniatura con errorBuilder no lanza excepción aunque el códec no decodifique HEIC en entorno de prueba.
    expect(tester.takeException(), isNull);

    // Enviar con Api.enviarConArchivos: ambos archivos se leen y viajan con MIME y extensión reales.
    http.Request? enviado;
    final api = Api(
      cliente: MockClient((r) async {
        enviado = r;
        return respuestaJson({'success': 1, 'msg': 'Listo'});
      }),
    );

    final resp = await tester.runAsync(() => api.enviarConArchivos(
          '/mi-panel/proceso/77/apartar',
          campos: {'confirmar': '1'},
          archivos: [
            (campo: 'fotos[]', archivo: lista[0], nombre: 'foto1.jpg', tipo: null),
            (campo: 'fotos[]', archivo: lista[1], nombre: 'foto2.jpg', tipo: null),
          ],
        ));

    expect(resp?['success'], 1);
    expect(enviado, isNotNull);
    final cuerpo = utf8.decode(enviado!.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('filename="foto1.png"'));
    expect(cuerpo, contains('content-type: image/png'));
    expect(cuerpo, contains('filename="foto2.heic"'));
    expect(cuerpo, contains('content-type: image/heic'));

    // Limpiar copias de staging creadas por la prueba.
    for (final f in lista) {
      if (f.existsSync()) f.deleteSync();
    }
  });
}
