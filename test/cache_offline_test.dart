import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CacheOffline serializa escrituras concurrentes de índice sin Null check operator', () async {
    final local = AlmacenEnMemoria();
    final cache = CacheOffline(
      local,
      usuarioId: () => 42,
      maxEntradas: 20,
    );

    await Future.wait<void>([
      for (var i = 1; i <= 10; i++)
        cache.guardar('/mi-panel/observaciones/datos', {'p': '$i'}, {'ok': true, 'i': i}),
    ]);

    for (var i = 1; i <= 10; i++) {
      final leido = await cache.leer('/mi-panel/observaciones/datos', {'p': '$i'});
      expect(leido?.datos['ok'], isTrue);
      expect(leido?.datos['i'], i);
    }
  });
}
