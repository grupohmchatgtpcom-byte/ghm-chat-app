import 'dart:async';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// La actualización de la app (0.7.4): 77 MB por datos se cortan, y empezar de cero cada vez no acababa nunca. Con
/// `continuar`, lo bajado se guarda y la siguiente vez se pide solo lo que falta (`Range`).
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('descarga_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final datos = List<int>.generate(1000, (i) => i % 256);

  test('una descarga cortada sigue desde lo ya bajado y queda entera', () async {
    final rangos = <String?>[];
    final api = Api(cliente: MockClient.streaming((r, _) async {
      rangos.add(r.headers['Range']);
      if (rangos.length == 1) {
        // La primera se corta a los 400 bytes.
        final c = StreamController<List<int>>();
        c.add(datos.sublist(0, 400));
        c.addError(const SocketException('se cortó'));
        unawaited(c.close());
        return http.StreamedResponse(c.stream, 200, contentLength: 1000);
      }
      final desde = int.parse(r.headers['Range']!.split('=')[1].split('-')[0]);
      return http.StreamedResponse(Stream.value(datos.sublist(desde)), 206, contentLength: 1000 - desde);
    }));
    final f = File('${tmp.path}/app.apk');

    await expectLater(api.descargar('https://x/descargar', f, tamanio: 1000, continuar: true), throwsA(isA<ApiError>()));
    expect(File('${f.path}.parcial').lengthSync(), 400, reason: 'lo bajado se queda');

    final progresos = <double>[];
    await api.descargar('https://x/descargar', f, tamanio: 1000, continuar: true, alProgreso: progresos.add);
    expect(f.readAsBytesSync(), datos);
    expect(rangos, [null, 'bytes=400-']);
    expect(progresos.first, greaterThan(0.4), reason: 'la barra sigue desde donde iba');
    expect(File('${f.path}.parcial').existsSync(), isFalse);
  });

  test('si el servidor no da trozos (200), empieza de cero y no mezcla', () async {
    File('${tmp.path}/app.apk.parcial').writeAsBytesSync([9, 9, 9]);
    final api = Api(cliente: MockClient.streaming((r, _) async => http.StreamedResponse(Stream.value(datos), 200, contentLength: 1000)));
    final f = File('${tmp.path}/app.apk');
    await api.descargar('https://x/descargar', f, tamanio: 1000, continuar: true);
    expect(f.readAsBytesSync(), datos);
  });

  test('sin continuar, una descarga cortada no deja nada (los adjuntos del chat)', () async {
    final api = Api(cliente: MockClient.streaming((r, _) async {
      final c = StreamController<List<int>>();
      c.add(datos.sublist(0, 400));
      c.addError(const SocketException('se cortó'));
      unawaited(c.close());
      return http.StreamedResponse(c.stream, 200, contentLength: 1000);
    }));
    final f = File('${tmp.path}/foto.jpg');
    await expectLater(api.descargar('https://x/archivo/1', f, tamanio: 1000), throwsA(isA<ApiError>()));
    expect(tmp.listSync(), isEmpty);
  });
}
