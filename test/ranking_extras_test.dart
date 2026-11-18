import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/asistencias_estado.dart';
import 'package:chat_ghm/pantallas/asistencias_ranking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Horas extras» en el ranking de asistencia (27 oct 2026), como `chat/asistencias_ranking.blade.php`: solo quien las
// hizo (desde un cuarto de hora), de más a menos y 1, 2, 3… sin empates (18 nov 2026): con las mismas horas, el mejor
// puesto de asistencia primero.

Map<String, dynamic> fila(int id, String nombre, double extras, {int pct = 80, int posicion = 1}) => {
      'colaborador_id': id,
      'nombre': nombre,
      'iniciales': nombre.substring(0, 2).toUpperCase(),
      'cargo': 'Vendedor',
      'empresa': 'GHM',
      'busqueda': nombre.toLowerCase(),
      'pct': pct,
      'nivel': 'Excelente',
      'tono': 'verde',
      'trabajados': 16,
      'faltas': 0,
      'tardes': 1,
      'extras': extras,
      'posicion': posicion,
    };

Map<String, dynamic> rankingJson() => {
      'ok': true,
      'periodo': 'mes',
      'fecha': '2026-10-01',
      'desde': '2026-10-01',
      'hasta': '2026-10-31',
      'titulo': 'Octubre 2026',
      'anterior': '2026-09-01',
      'siguiente': null,
      'hoy': '2026-10-27',
      'filas': [
        fila(8, 'Ana Pérez', 5.5, pct: 92),
        fila(7, 'Lionel Urrieta', 0.1, pct: 85, posicion: 2),
        fila(9, 'Pedro Díaz', 5.5, pct: 70, posicion: 3),
        fila(5, 'Luis Gómez', 2, pct: 60, posicion: 4),
      ],
      'sin_contar': [
        {'colaborador_id': 3, 'nombre': 'Rosa Mar', 'justificadas': 2, 'pendientes': 0, 'busqueda': 'rosa mar'},
      ],
      'resumen': {'personas': 4, 'promedio': 77, 'excelentes': 2, 'regulares': 2, 'deficientes': 0, 'faltas': 0, 'tardes': 4, 'extras': 13.1, 'con_extras': 3},
    };

void main() {
  test('las filas con horas extras: desde un cuarto de hora, de más a menos y 1, 2, 3 aunque empaten', () {
    final f = filasDeExtras(rankingJson()['filas'] as List<Map<String, dynamic>>);
    expect(f.map((x) => x['nombre']), ['Ana Pérez', 'Pedro Díaz', 'Luis Gómez'], reason: 'Lionel no llega al cuarto de hora');
    expect(f.map((x) => x['puesto_extras']), [1, 2, 3]);
    expect(horasExtra(13), '13 h');
    expect(horasExtra(81.44), '81,4 h');
    expect(horasExtra(0.25), '0,3 h');
  });

  test('con las mismas horas desempata el puesto de asistencia, no el nombre', () {
    final f = filasDeExtras([
      fila(1, 'Ana Pérez', 3, posicion: 5),
      fila(2, 'Zoe Ruiz', 3, posicion: 2),
      fila(3, 'Beto Gil', 4, posicion: 9),
    ]);
    expect(f.map((x) => x['nombre']), ['Beto Gil', 'Zoe Ruiz', 'Ana Pérez']);
    expect(f.map((x) => x['puesto_extras']), [1, 2, 3]);
  });

  testWidgets('«Horas extras»: el total, quién las hizo y de más a menos; lo elegido se recuerda en el teléfono', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = Api(cliente: MockClient((r) async => respuestaJson(rankingJson())));
    final e = AsistenciasEstado(api);
    final local = AlmacenEnMemoria();
    await tester.pumpWidget(MaterialApp(home: RankingPantalla(e: e, local: local)));
    await tester.pumpAndSettle();
    expect(find.text('77 %'), findsOneWidget, reason: 'abre en «Asistencia», el ranking de siempre');
    expect(find.text('Lionel Urrieta'), findsOneWidget);

    await tester.tap(find.text('Horas extras'));
    await tester.pumpAndSettle();
    expect(local.datos['ranking_orden'], 'extras');
    expect(find.text('13 h'), findsOneWidget, reason: 'el total de quien las hizo');
    expect(find.text('3 personas las hicieron · de 4 personas en el ranking'), findsOneWidget);
    expect(find.text('Lionel Urrieta'), findsNothing, reason: 'menos de un cuarto de hora no sale');
    expect(find.text('5,5 h'), findsNWidgets(2));
    expect(find.text('2 h'), findsOneWidget);
    expect(find.text('extra'), findsNWidgets(3));
    expect(find.text('Rosa Mar · 2 justificadas'), findsNothing);
    expect(find.textContaining('sin días que contar'), findsNothing, reason: 'con «Horas extras» no se enseñan');
    final ana = tester.getTopLeft(find.text('Ana Pérez')).dy;
    final luis = tester.getTopLeft(find.text('Luis Gómez')).dy;
    expect(ana, lessThan(luis));

    await tester.enterText(find.byType(TextField), 'lionel');
    await tester.pumpAndSettle();
    expect(find.text('Nadie con «lionel» hizo horas extras en este período.'), findsOneWidget);

    // Otra vez en el ranking: abre ya en «Horas extras».
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: RankingPantalla(e: e, local: local)));
    await tester.pumpAndSettle();
    expect(find.text('13 h'), findsOneWidget);
    e.dispose();
  });
}
