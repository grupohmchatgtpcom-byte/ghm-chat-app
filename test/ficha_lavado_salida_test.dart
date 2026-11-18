import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Las fichas «Lavado de carro» y «Salida de vehículo» (18 nov 2026, `lavado_vehiculo` y `salida_vehiculo`), contra el
// snapshot que arman `Lavado::publicar` y `Salida::publicar` y como las pinta la web (`renderizarTarjetaLavado`,
// `renderizarTarjetaSalida`).

const _vistas = ['Frente', 'Lado del chofer', 'Atrás', 'Lado del copiloto'];
const _claves = ['frente', 'chofer', 'atras', 'copiloto'];

FichaAccion lavado({String empezo = 'ANA PÉREZ', String observacion = 'Tenía barro en los guardafangos.', String inicioFecha = '2026-11-18', int minutos = 65}) =>
    FichaAccion.fromJson({
      'clave': 'lavado_vehiculo',
      'entidad_tipo': 'lavado_vehiculo',
      'entidad_id': 41,
      'snapshot': {
        'titulo': 'Lavado de carro',
        'push': '🧽 Iveco Daily lavado · el próximo, el sábado 28 nov',
        'lavado_id': 41,
        'vehiculo': 'Iveco Daily',
        'placa': 'IV777',
        'fecha': '2026-11-18',
        'hora': '4:30 pm',
        'inicio_fecha': inicioFecha,
        'inicio_hora': '3:25 pm',
        'minutos': minutos,
        'por': 'JESUS RUIZ',
        'empezo': empezo,
        'observacion': observacion,
        'proximo': '2026-11-28',
        'cada': 10,
        'fotos': [
          for (var i = 0; i < 4; i++)
            {'a': _vistas[i], 'antes': 'uploads/lavado_vehiculo/2026/11/v4_antes_${_claves[i]}.jpg', 'despues': 'uploads/lavado_vehiculo/2026/11/v4_despues_${_claves[i]}.jpg'},
        ],
      },
    });

FichaAccion salida({String observacion = 'Lleva 20 cajas de aceite.'}) => FichaAccion.fromJson({
      'clave': 'salida_vehiculo',
      'entidad_tipo': 'salida_vehiculo',
      'entidad_id': 501,
      'snapshot': {
        'titulo': 'Salida de vehículo',
        'push': '🚗 Salió Ford Ranger · a Galpón de Maturín',
        'salida_id': 501,
        'vehiculo': 'Ford Ranger',
        'placa': 'XY999',
        'destino': 'Galpón de Maturín',
        'fecha': '2026-11-18',
        'hora': '7:50 am',
        'por': 'JESUS RUIZ',
        'observacion': observacion,
        'fotos': [
          for (var i = 0; i < 4; i++) {'a': _vistas[i], 'foto': 'uploads/salida_vehiculo/2026/11/v2_salida_${_claves[i]}.jpg'},
        ],
      },
    });

Future<void> pintar(WidgetTester tester, FichaAccion f) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: Api())))),
  ));
  await tester.pump();
}

void main() {
  test('cada una tiene su tipo, sin conversación de comentarios (no salen por las Reglas)', () {
    expect(tipoDeFicha(lavado()), TipoFicha.lavadoVehiculo);
    expect(tipoDeFicha(salida()), TipoFicha.salidaVehiculo);
    expect(comentariosDe(lavado()), isNull);
    expect(comentariosDe(salida()), isNull);
    // Solo por la clave (una ficha guardada sin tipo) también.
    expect(tipoDeFicha(FichaAccion(clave: 'salida_vehiculo', entidadTipo: '', entidadId: 0, snapshot: const {})), TipoFicha.salidaVehiculo);
  });

  testWidgets('el lavado, como la web: el sello, el carro, el antes y el después de cada vista, el próximo y quién', (tester) async {
    await pintar(tester, lavado());
    expect(find.text('Lavado de carro'), findsOneWidget);
    expect(find.text('✅ Lavado'), findsOneWidget);
    expect(find.text('Iveco Daily'), findsOneWidget);
    expect(find.text('IV777'), findsOneWidget);
    expect(find.text('ANTES'), findsOneWidget);
    expect(find.text('DESPUÉS'), findsOneWidget);
    for (final v in _vistas) {
      expect(find.text(v), findsOneWidget, reason: 'una fila por vista');
    }
    expect(find.text('✅ Quedó lavado'), findsOneWidget);
    expect(find.text('El próximo lavado le toca el sábado 28 nov (cada 10 días).'), findsOneWidget);
    expect(find.text('📝 OBSERVACIÓN'), findsOneWidget);
    expect(find.text('Tenía barro en los guardafangos.'), findsOneWidget);
    expect(find.text('Lavado por'), findsOneWidget);
    expect(find.text('Ana Pérez lo empezó · Jesus Ruiz lo terminó'), findsOneWidget);
    expect(find.text('Terminado'), findsOneWidget);
    expect(find.text('miércoles 18 nov, 4:30 pm'), findsOneWidget);
    expect(find.text('Tardó'), findsOneWidget);
    expect(find.text('1 h 5 min · empezó a las 3:25 pm'), findsOneWidget);
    expect(find.text('8 fotos · toca una para verla en grande'), findsOneWidget);
    expect(find.textContaining('Ver ficha'), findsNothing, reason: 'sin el botón que daría 404');

    // Las 8, en el orden de la tabla: el después de «Frente» es la segunda.
    await tester.tap(find.byKey(const ValueKey('lavado_foto_1')));
    await tester.pumpAndSettle();
    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(find.text('Frente · después'), findsOneWidget);
    expect(find.text('2 de 8'), findsOneWidget);
  });

  testWidgets('el lavado de una sola persona, empezado otro día y sin observación', (tester) async {
    await pintar(tester, lavado(empezo: '', observacion: '', inicioFecha: '2026-11-17', minutos: 1505));
    expect(find.text('Jesus Ruiz'), findsOneWidget);
    expect(find.textContaining('lo empezó'), findsNothing);
    expect(find.text('25 h 5 min · empezó martes 17 nov, 3:25 pm'), findsOneWidget);
    expect(find.text('📝 OBSERVACIÓN'), findsNothing);
  });

  testWidgets('la salida, como la web: la hora en el sello, a dónde va en grande, las 4 vistas y quién', (tester) async {
    await pintar(tester, salida());
    expect(find.text('Salida de vehículo'), findsOneWidget);
    expect(find.text('7:50 am'), findsOneWidget, reason: 'el sello');
    expect(find.text('Ford Ranger'), findsOneWidget);
    expect(find.text('XY999'), findsOneWidget);
    expect(find.text('VA A'), findsOneWidget);
    expect(find.text('Galpón de Maturín'), findsOneWidget);
    for (final v in _vistas) {
      expect(find.text(v), findsOneWidget, reason: 'cada foto con el nombre de su vista');
    }
    expect(find.text('Lleva 20 cajas de aceite.'), findsOneWidget);
    expect(find.text('Marcada por'), findsOneWidget);
    expect(find.text('Jesus Ruiz'), findsOneWidget);
    expect(find.text('Salió'), findsOneWidget);
    expect(find.text('miércoles 18 nov, 7:50 am'), findsOneWidget);
    expect(find.text('4 fotos · toca una para verla en grande'), findsOneWidget);
    expect(find.textContaining('Ver ficha'), findsNothing);

    // Dos columnas de fotos cuadradas.
    final a = tester.getSize(find.byKey(const ValueKey('salida_foto_0')));
    final b = tester.getSize(find.byKey(const ValueKey('salida_foto_1')));
    expect(a.width, closeTo(a.height, 0.5));
    expect(b, a);
    expect(tester.getTopLeft(find.byKey(const ValueKey('salida_foto_1'))).dy, tester.getTopLeft(find.byKey(const ValueKey('salida_foto_0'))).dy);

    await tester.tap(find.byKey(const ValueKey('salida_foto_2')));
    await tester.pumpAndSettle();
    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(find.text('Atrás'), findsOneWidget, reason: 'cada foto con su vista');
    expect(find.text('3 de 4'), findsOneWidget);
  });

  testWidgets('una salida sin fotos ni observación no deja huecos', (tester) async {
    final f = salida(observacion: '');
    f.snapshot['fotos'] = <Map<String, dynamic>>[];
    await pintar(tester, f);
    expect(find.text('Galpón de Maturín'), findsOneWidget);
    expect(find.text('Fotos'), findsNothing);
    expect(find.text('📝 OBSERVACIÓN'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
