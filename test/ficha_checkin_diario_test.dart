import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// La ficha «Check-in diario del vehículo» (31 oct 2026, `checkin_diario`), contra el snapshot que arma el servidor y
// como la pinta la web (`renderizarTarjetaCheckinDiario`).

FichaAccion checkin({int alertas = 2, List<Map<String, dynamic>>? respuestas, String observacion = 'La llanta trasera se ve baja.'}) => FichaAccion.fromJson({
      'clave': 'checkin_diario',
      'entidad_tipo': 'checkin_diario',
      'entidad_id': 31,
      'snapshot': {
        'titulo': 'Check-in diario',
        'push': 'Check-in diario de la Toyota Hilux',
        'diario_id': 31,
        'vehiculo': 'Toyota Hilux',
        'placa': 'AB123CD',
        'fecha': '2026-10-31',
        'hora': '9:36 am',
        'por': 'Juan Pérez',
        'alertas': alertas,
        'observacion': observacion,
        'respuestas': respuestas ??
            [
              {'p': 'Kilometraje', 'r': '120.450', 'mal': false, 'foto': 'uploads/checkin_diario/2026/10/km.jpg'},
              {'p': 'Llantas', 'r': 'Baja', 'mal': true, 'foto': 'uploads/checkin_diario/2026/10/llanta.jpg'},
              {'p': 'Tablero', 'r': '', 'mal': false, 'foto': 'uploads/checkin_diario/2026/10/tablero.jpg'},
              {'p': 'Nivel de aceite', 'r': 'Bajo', 'mal': true, 'foto': null},
              {'p': 'Luces', 'r': 'Bien', 'mal': false, 'foto': null},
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
  test('tiene su propio tipo, sin conversación de comentarios', () {
    expect(tipoDeFicha(checkin()), TipoFicha.checkinDiario);
    expect(comentariosDe(checkin()), isNull);
  });

  testWidgets('como la web: el sello de lo que hay por revisar, el carro, las fotos con su respuesta, las filas, la nota y el pie', (tester) async {
    await pintar(tester, checkin());
    expect(find.text('Check-in diario'), findsOneWidget);
    expect(find.text('⚠️ 2 por revisar'), findsOneWidget);
    expect(find.text('Toyota Hilux'), findsOneWidget);
    expect(find.text('AB123CD'), findsOneWidget);
    expect(find.text('Kilometraje'), findsOneWidget);
    expect(find.text('120.450'), findsOneWidget);
    expect(find.text('Foto'), findsOneWidget, reason: 'la del tablero no trae respuesta escrita');
    expect(find.text('⚠️ Revisar'), findsOneWidget, reason: 'la foto de las llantas');
    expect(find.text('Nivel de aceite'), findsOneWidget);
    expect(find.text('⚠️ Bajo'), findsOneWidget, reason: 'la respuesta mala sin foto, en rojo');
    expect(find.text('Bien'), findsOneWidget);
    expect(find.text('“La llanta trasera se ve baja.”'), findsOneWidget);
    expect(find.text('👤 Juan Pérez'), findsOneWidget);
    expect(find.text('🕐 9:36 am'), findsOneWidget);
    expect(find.text('📸 3 fotos'), findsOneWidget);
    expect(find.textContaining('Ver ficha'), findsNothing, reason: 'sin el botón que daba 404');

    // Dos cuadradas y la tercera, impar, a lo ancho.
    final a = tester.getSize(find.byKey(const ValueKey('checkin_foto_0')));
    final b = tester.getSize(find.byKey(const ValueKey('checkin_foto_1')));
    final c = tester.getSize(find.byKey(const ValueKey('checkin_foto_2')));
    expect(a.width, closeTo(a.height, 0.5));
    expect(b, a);
    expect(c.width, greaterThan(a.width * 1.9));
    expect(c.height, closeTo(c.width * 10 / 16, 0.5));

    await tester.tap(find.byKey(const ValueKey('checkin_foto_1')));
    await tester.pumpAndSettle();
    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(find.text('Llantas: Baja'), findsOneWidget, reason: 'cada foto con su «Pregunta: respuesta»');
    expect(find.text('2 de 3'), findsOneWidget);
  });

  testWidgets('sin nada por revisar: «Todo bien»; sin fotos ni nota, solo las filas', (tester) async {
    await pintar(
      tester,
      checkin(alertas: 0, observacion: '', respuestas: [
        {'p': 'Luces', 'r': 'Bien', 'mal': false, 'foto': null},
      ]),
    );
    expect(find.text('✅ Todo bien'), findsOneWidget);
    expect(find.text('Luces'), findsOneWidget);
    expect(find.textContaining('📸'), findsNothing);
    expect(find.textContaining('“'), findsNothing);
  });
}
