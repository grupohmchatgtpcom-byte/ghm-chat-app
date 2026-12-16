import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/comentarios_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ComentariosObsFake extends ComentariosEstado {
  _ComentariosObsFake(this._info) : super(Api());

  final InfoComentarios? _info;

  @override
  InfoComentarios? de(String tipo, int id) => tipo == 'observacion' ? _info : null;
}

FichaAccion _fichaObs(Map<String, dynamic> snap, {int id = 42}) =>
    FichaAccion(clave: 'observacion', entidadTipo: 'observacion', entidadId: id, snapshot: snap);

void main() {
  test('comentariosDe usa tipo y departamento en el titulo del hilo', () {
    final c = comentariosDe(_fichaObs({
      'id': 42,
      'tipo': 'Idea de desarrollo',
      'departamento': 'Desarrollo de Software',
    }));
    expect(c?.tipo, 'observacion');
    expect(c?.id, 42);
    expect(c?.titulo, 'Idea de desarrollo · Desarrollo de Software');
  });

  testWidgets('muestra tarea directa, departamento, tipo y boton de comentar', (tester) async {
    final com = _ComentariosObsFake(const InfoComentarios(conteo: 0, sinLeer: 0, autores: []));
    final ficha = _fichaObs({
      'id': 42,
      'clase': 'solicitud',
      'clase_label': 'Tarea directa',
      'es_directa': true,
      'flujo_estado': 'por_hacer',
      'prioridad': 'alta',
      'prioridad_label': 'Alta',
      'seccion': 'Desarrollo de Software',
      'departamento': 'Desarrollo de Software',
      'seccion_color': '#2563eb',
      'tipo': 'Idea de desarrollo',
      'categoria': 'Idea de desarrollo',
      'descripcion': 'COLOCARLE BUSCADOR',
      'autor': 'Henry Maurera',
      'fecha': '2026-12-16 12:38',
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: Api(), comentarios: com)),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('obs_ficha_clasif')), findsOneWidget);
    expect(find.text('Tarea directa'), findsOneWidget);
    expect(find.textContaining('DEPARTAMENTO:'), findsOneWidget);
    expect(find.textContaining('Desarrollo de Software'), findsOneWidget);
    expect(find.textContaining('TIPO:'), findsOneWidget);
    expect(find.textContaining('Idea de desarrollo'), findsOneWidget);
    expect(find.textContaining('Comentar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('muestra observacion ligera con destinatario, departamento y tipo', (tester) async {
    final ficha = _fichaObs({
      'id': 43,
      'clase': 'observacion',
      'clase_label': 'Observación',
      'flujo_estado': 'obs_pendiente',
      'prioridad': 'media',
      'prioridad_label': 'Media',
      'seccion': 'Operaciones',
      'departamento': 'Operaciones',
      'destinatario_nombre': 'Carlos Pérez',
      'tipo': 'Sugerencia',
      'descripcion': 'Revisar inventario de filtros',
      'autor': 'Ana',
      'fecha': '2026-12-16 13:00',
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: Api())),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('obs_ficha_clasif')), findsOneWidget);
    expect(find.text('Observación'), findsOneWidget);
    expect(find.textContaining('Operaciones'), findsOneWidget);
    expect(find.textContaining('Sugerencia'), findsOneWidget);
    expect(find.textContaining('Para: Carlos Pérez'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('muestra departamento y tipo aunque la ficha no tenga flujo_estado', (tester) async {
    final ficha = _fichaObs({
      'id': 44,
      'prioridad': 'baja',
      'prioridad_label': 'Baja',
      'seccion': 'Soporte Técnico',
      'tipo': 'Mantenimiento',
      'descripcion': 'Actualizar impresora de caja 2',
      'autor': 'Luis',
      'fecha': '2026-12-16 14:00',
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: Api())),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.byKey(const ValueKey('obs_ficha_pasos')), findsNothing);
    expect(find.byKey(const ValueKey('obs_ficha_clasif')), findsOneWidget);
    expect(find.textContaining('Soporte Técnico'), findsOneWidget);
    expect(find.textContaining('Mantenimiento'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
