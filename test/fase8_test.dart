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

  test('«Más tarde» la deja 3 horas; la obligatoria sale siempre', () async {
    var obligatoria = false;
    final api = Api(cliente: MockClient((r) async => respuestaJson(
        {'ok': true, 'hay': true, 'version': '9.9.9', 'build': buildApp + 1, 'notas': '', 'obligatoria': obligatoria, 'tamanio': 0})));
    final a = Actualizador(api, local: AlmacenEnMemoria());
    final t0 = DateTime(2026, 10, 23, 9);
    final v = await a.paraOfrecer(ahora: t0);
    expect(v, isNotNull);
    await a.aplazar(v!, ahora: t0);
    expect(await a.paraOfrecer(ahora: t0.add(const Duration(hours: 1))), isNull, reason: 'aplazada hace una hora');
    expect(await a.paraOfrecer(ahora: t0.add(const Duration(hours: 4))), isNotNull, reason: 'pasaron las 3 horas');
    obligatoria = true;
    expect(await a.paraOfrecer(ahora: t0.add(const Duration(minutes: 5))), isNotNull, reason: 'la obligatoria no se aplaza');
  });
}
