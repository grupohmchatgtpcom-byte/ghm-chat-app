import 'package:chat_ghm/api/actualizador.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La app se actualiza sola (fase 8): pregunta la versión publicada (`GET version`) y la ofrece si es más nueva.
void main() {
  test('ofrece la versión publicada si su número es mayor que el de esta', () async {
    var build = buildApp + 3;
    final api = Api(cliente: MockClient((r) async {
      expect(r.url.path, endsWith('/version'));
      return respuestaJson({'ok': true, 'hay': true, 'version': '9.9.9', 'build': build, 'notas': 'Lo nuevo', 'obligatoria': false, 'tamanio': 31457280});
    }));
    final a = Actualizador(api);
    final v = await a.buscar();
    expect(v?.version, '9.9.9');
    expect(v?.tamanioLegible, '30,0 MB');

    build = buildApp;
    expect(await a.buscar(), isNull, reason: 'la misma compilación no se ofrece');
  });

  test('sin versión publicada o sin red, nada', () async {
    expect(await Actualizador(Api(cliente: MockClient((_) async => respuestaJson({'ok': true, 'hay': false})))).buscar(), isNull);
    expect(await Actualizador(Api(cliente: MockClient((_) async => respuestaJson({'error': 'x'}, 500)))).buscar(), isNull);
  });

  test('solo pregunta una vez al día', () async {
    var preguntas = 0;
    final api = Api(cliente: MockClient((r) async {
      preguntas++;
      return respuestaJson({'ok': true, 'hay': false});
    }));
    final a = Actualizador(api, local: AlmacenEnMemoria());
    await a.buscarSiToca();
    await a.buscarSiToca();
    expect(preguntas, 1);
  });
}
