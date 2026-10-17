import 'package:chat_ghm/api/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  test('manda el token y lee el JSON', () async {
    http.Request? pedida;
    final api = Api(cliente: MockClient((r) async {
      pedida = r;
      return respuestaJson({'ok': true, 'nombre': 'José'});
    }))
      ..token = 'ghmc_abc';

    final r = await api.get('/arranque', query: {'x': '1'});

    expect(r['nombre'], 'José');
    expect(pedida!.headers['Authorization'], 'Bearer ghmc_abc');
    expect(pedida!.headers['Accept'], 'application/json');
    expect(pedida!.url.path, '/api/chat/v1/arranque');
    expect(pedida!.url.queryParameters['x'], '1');
  });

  test('POST de formulario, como la web', () async {
    http.Request? pedida;
    final api = Api(cliente: MockClient((r) async {
      pedida = r;
      return respuestaJson({'ok': true});
    }));
    await api.post('/ajax/enviar', {'conversacion_id': '5', 'contenido': 'hola'});
    expect(pedida!.method, 'POST');
    expect(pedida!.bodyFields['contenido'], 'hola');
  });

  test('un token que ya no vale avisa para volver a vincular', () async {
    ApiError? avisado;
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': false, 'error': 'Este teléfono ya no está vinculado.', 'motivo': 'token'}, 401)))
      ..alPerderSesion = (e) => avisado = e;

    await expectLater(api.get('/arranque'), throwsA(isA<ApiError>().having((e) => e.sesionPerdida, 'sesionPerdida', isTrue)));
    expect(avisado?.mensaje, 'Este teléfono ya no está vinculado.');
  });

  test('un 403 de acceso NO saca de la sesión', () async {
    var avisado = false;
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': false, 'error': 'Tu usuario está inactivo.', 'motivo': 'acceso'}, 403)))
      ..alPerderSesion = (_) => avisado = true;

    await expectLater(api.get('/arranque'), throwsA(isA<ApiError>().having((e) => e.motivo, 'motivo', 'acceso')));
    expect(avisado, isFalse);
  });

  test('una página de error en HTML da un mensaje entendible', () async {
    final api = Api(cliente: MockClient((_) async => http.Response('<html>Error</html>', 500)));
    await expectLater(api.get('/ajax/poll'), throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'El servidor respondió 500.')));
  });

  test('sin red', () async {
    final api = Api(cliente: MockClient((_) async => throw http.ClientException('sin red')));
    await expectLater(api.get('/ajax/poll'), throwsA(isA<ApiError>().having((e) => e.sinRed, 'sinRed', isTrue)));
  });

  test('la dirección de un adjunto va a la API', () {
    expect(Api().urlArchivo(77), endsWith('/api/chat/v1/archivo/77'));
  });
}
