import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/pantallas/observacion_nueva.dart';
import 'package:chat_ghm/ui/checkin_piezas.dart';
import 'package:chat_ghm/ui/control_vehiculo_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  Api apiMock() {
    final cliente = MockClient((req) async {
      if (req.url.path.endsWith('/observaciones/escribir')) {
        return respuestaJson({
          'success': true,
          'usa_flujo_departamento': true,
          'secciones_crear': [
            {
              'id': 1,
              'nombre': 'Operaciones',
              'color': '#0F766E',
              'requiere_aprobacion': false,
              'puede_crear_directa': true,
              'puede_asignar_al_crear': true,
              'tipos': [
                {'id': 10, 'nombre': 'General'},
              ],
              'responsables': [
                {'id': 7, 'nombre': 'Marcos Salazar'},
              ],
            },
          ],
          'usuarios_destino': [
            {'id': 7, 'nombre': 'Marcos Salazar'},
          ],
          'tipos': [
            {'id': 10, 'nombre': 'General'},
          ],
        });
      }
      return respuestaJson({'success': true});
    });
    return Api(cliente: cliente);
  }

  testWidgets('cabeceras compartidas renderizan BotonObservacionCheckin sin overflow en 360px', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = apiMock();
    await tester.pumpWidget(
      Provider<AppEstado?>.value(
        value: null,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (ctx) => cabeceraCheckin(ctx, titulo: 'Checkin equipos muy largo', subtitulo: 'Subtítulo breve', api: api),
                ),
                CabeceraControl(titulo: 'Control diario de vehículo', sub: 'Cada carro, de lunes a sábado', api: api),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      const Expanded(child: Text('Barra compacta')),
                      BotonObservacionCheckin(key: const ValueKey('btn_compacto'), api: api, soloIcono: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Observación'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('btn_compacto')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tocar BotonObservacionCheckin abre ObservacionNuevaPantalla en modo observacion', (tester) async {
    final api = apiMock();
    await tester.pumpWidget(
      Provider<AppEstado?>.value(
        value: null,
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              title: const Text('Vehículos'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Center(child: BotonObservacionCheckin(api: api)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('btn_obs_checkin')));
    await tester.pumpAndSettle();

    final pantalla = tester.widget<ObservacionNuevaPantalla>(find.byType(ObservacionNuevaPantalla));
    expect(pantalla.claseInicial, 'observacion');
    expect(pantalla.desdeChat, isFalse);
  });
}
