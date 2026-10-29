import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_cobro.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La clave de envío del POS (29 oct 2026, `App\PosApp\EnvioUnico` del servidor): con internet malo un pedido llega y
/// su respuesta se pierde; al reintentarlo —o al seguir su borrador— va con la MISMA clave y el servidor contesta lo de
/// la primera vez en vez de guardar otro.
void main() {
  PosEstado solicitud(Api api) => PosEstado(api: api, tipo: 'pop')
    ..ubicacion = 19
    ..cliente = {'id': 77, 'text': 'ZZ Bodega'}
    ..lineas.add(LineaPos(ProductoPos.desde({'variation_id': 501, 'nombre': 'Afiche GHM', 'tipo': 'single', 'precios': []}), 3));

  test('el reintento lleva la misma clave; al salir bien, el aviso del servidor queda y la clave cambia', () async {
    final enviados = <Map<String, dynamic>>[];
    var perderRespuesta = true;
    final api = Api(cliente: MockClient((http.Request r) async {
      if (!r.url.path.endsWith('/pos/guardar')) return respuestaJson({'success': true});
      enviados.add(jsonDecode(r.body) as Map<String, dynamic>);
      // La primera llega al servidor pero su respuesta no vuelve.
      if (perderRespuesta) {
        perderRespuesta = false;
        throw const SocketException('Sin red');
      }
      return respuestaJson({'success': true, 'msg': 'Solicitud registrada.', 'repetido': true, 'cambios_perdidos': true, 'aviso': 'Esto ya se había guardado.'});
    }));
    final e = solicitud(api);
    final clave = e.claveEnvio;
    expect(clave, matches(RegExp(r'^[A-Za-z0-9_-]{8,80}$')), reason: 'la que acepta el servidor');

    await expectLater(e.guardar(), throwsA(isA<ApiError>().having((x) => x.sinRed, 'sinRed', isTrue)));
    expect(e.claveEnvio, clave, reason: 'falló: la clave se queda para el reintento');
    expect(await e.guardar(), 'Solicitud registrada.');

    expect(enviados, hasLength(2));
    expect(enviados[0]['clave_envio'], clave);
    expect(enviados[1]['clave_envio'], clave, reason: 'el reintento es el MISMO envío');
    expect(e.avisoEnvio, 'Esto ya se había guardado.');
    expect(e.claveEnvio, isNot(clave), reason: 'salió bien: el siguiente envío es otro');
    e.dispose();
  });

  test('la clave va en el borrador: seguirlo y reenviarlo no duplica', () {
    final e = solicitud(Api());
    final b = jsonDecode(jsonEncode(e.paraBorrador())) as Map<String, dynamic>;
    expect(b['clave_envio'], e.claveEnvio);
    final otra = PosEstado(api: Api(), tipo: 'pop')..seguirBorrador(b);
    expect(otra.claveEnvio, e.claveEnvio);
    e.dispose();
    otra.dispose();
  });

  testWidgets('el aviso de un envío repetido con cambios se enseña; sin aviso, nada', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              TextButton(onPressed: () => avisarEnvioRepetido(context, 'Esto ya se había guardado.'), child: const Text('con')),
              TextButton(onPressed: () => avisarEnvioRepetido(context, null), child: const Text('sin')),
            ],
          ),
        ),
      ),
    ));
    await tester.tap(find.text('sin'));
    await tester.pumpAndSettle();
    expect(find.text('Ya estaba guardado'), findsNothing);
    await tester.tap(find.text('con'));
    await tester.pumpAndSettle();
    expect(find.text('Ya estaba guardado'), findsOneWidget);
    expect(find.text('Esto ya se había guardado.'), findsOneWidget);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('Ya estaba guardado'), findsNothing);
  });
}
