import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart' show CameraPlatform;
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' show ImageSource;

// La cámara DENTRO de la app (30 oct 2026): con la del teléfono, la app quedaba en segundo plano y un teléfono con poca
// memoria la cerraba, y la foto se perdía (lo mismo que al navegador con el Proceso en la web).

/// Una cámara de mentira: lo que contesta `availableCameras`.
class _CamaraFalsa extends CameraPlatform {
  _CamaraFalsa(this.camaras);

  final Future<List<CameraDescription>> Function() camaras;

  @override
  Future<List<CameraDescription>> availableCameras() => camaras();
}

void main() {
  test('la foto se endereza y se achica a su lado mayor, en JPEG', () async {
    final dir = Directory.systemTemp.createTempSync('camara_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Como la guarda la cámara: 3000 × 2000 en los píxeles y «gírala 90°» en el EXIF (el teléfono estaba de pie).
    final foto = img.Image(width: 3000, height: 2000);
    img.fill(foto, color: img.ColorRgb8(200, 30, 30));
    foto.exif.imageIfd.orientation = 6;
    final ruta = '${dir.path}/tomada.jpg';
    File(ruta).writeAsBytesSync(img.encodeJpg(foto, quality: 95));

    final hecha = await achicarFoto(ruta, 1600, 72);
    expect(hecha, isNot(ruta));
    final leida = img.decodeJpg(File(hecha).readAsBytesSync())!;
    expect(leida.height, 1600, reason: 'de pie, como se tomó, y con su lado mayor en 1.600');
    expect(leida.width, inInclusiveRange(1066, 1067));
    expect(File(hecha).lengthSync(), lessThan(File(ruta).lengthSync()));

    final chica = img.Image(width: 800, height: 600);
    final rutaChica = '${dir.path}/chica.jpg';
    File(rutaChica).writeAsBytesSync(img.encodeJpg(chica));
    final igual = img.decodeJpg(File(await achicarFoto(rutaChica, 1600, 72)).readAsBytesSync())!;
    expect((igual.width, igual.height), (800, 600), reason: 'una más chica no se agranda');
  });

  testWidgets('pedirFoto con la cámara va a la de la app (y las pruebas ponen la suya)', (tester) async {
    final pedidas = <(int, int, bool)>[];
    camaraDePrueba = (lado, calidad, frontal) async {
      pedidas.add((lado, calidad, frontal));
      return XFile('/tmp/foto.jpg');
    };
    addTearDown(() => camaraDePrueba = null);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final x = await pedirFoto(ctx, ImageSource.camera, lado: 1280, calidad: 65);
    expect(x?.path, '/tmp/foto.jpg');
    expect(pedidas, [(1280, 65, false)]);
  });

  testWidgets('sin permiso para la cámara lo dice, con dónde darlo, y no ofrece la del teléfono', (tester) async {
    CameraPlatform.instance = _CamaraFalsa(() async => throw CameraException('CameraAccessDenied', 'denegado'));
    await tester.pumpWidget(const MaterialApp(home: CamaraPantalla()));
    await tester.pumpAndSettle();
    expect(find.text('La app no tiene permiso para usar la cámara.'), findsOneWidget);
    expect(find.textContaining('Ajustes › Aplicaciones › GHM Chat › Permisos › Cámara'), findsOneWidget);
    expect(find.text('Usar la cámara del teléfono'), findsNothing, reason: 'sin el permiso, tampoco abriría');
    expect(find.text('Intentar otra vez'), findsOneWidget);
  });

  testWidgets('sin cámara que abrir, ofrece la del teléfono y cerrar devuelve nada', (tester) async {
    CameraPlatform.instance = _CamaraFalsa(() async => const []);
    Object? devuelto = 'sin cerrar';
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Center(
          child: TextButton(
            onPressed: () async => devuelto = await Navigator.of(c).push<Object>(MaterialPageRoute(builder: (_) => const CamaraPantalla())),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Este teléfono no tiene una cámara disponible.'), findsOneWidget);
    expect(find.text('Usar la cámara del teléfono'), findsOneWidget);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(devuelto, isNull);
  });
}
