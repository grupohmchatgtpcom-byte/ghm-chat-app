import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/fotos.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/estado/asistencias_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/asistencias_ranking.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/avatar.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/foto_de_perfil.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Las fotos de perfil y de grupo (26 oct 2026): la de cada persona es la de su usuario del sistema y llega en la
/// lista, el detalle y el mapa de fotos (`ajax/fotos?accion=mapa`); el avatar la pinta encima de las iniciales.
void main() {
  setUp(() => FotosDeGente.instancia.reiniciar());

  test('la lista y el detalle traen la foto', () {
    final c = Conversacion.fromJson({'id': 3, 'tipo': 'privada', 'titulo': 'Ana', 'otro_usuario_id': 7, 'foto': '/uploads/media/1_ana.jpg'});
    expect(c.foto, '/uploads/media/1_ana.jpg');
    expect(c.toJson()['foto'], '/uploads/media/1_ana.jpg', reason: 'se guarda en el teléfono con la lista');
    expect(Conversacion.fromJson({'id': 4, 'tipo': 'grupo', 'titulo': 'G'}).foto, '');

    final g = DetalleChat.fromJson({
      'tipo': 'grupo', 'id': 9, 'titulo': 'Ventas', 'foto_url': '/uploads/chat_grupos/x.jpg', 'puede_foto': true,
      'miembros': [{'usuario_id': 7, 'nombre_display': 'Ana', 'foto': '/uploads/media/1_ana.jpg'}],
    });
    expect(g.foto, '/uploads/chat_grupos/x.jpg');
    expect(g.puedeFoto, isTrue);
    expect(g.miembros.single.foto, '/uploads/media/1_ana.jpg');

    final p = DetalleChat.fromJson({'tipo': 'privada', 'id': 3, 'usuario': {'id': 7, 'nombre': 'Ana', 'foto': '/uploads/media/1_ana.jpg'}});
    expect(p.foto, '/uploads/media/1_ana.jpg', reason: 'en un privado, la de la otra persona');
    expect(p.puedeFoto, isFalse);
  });

  test('el mapa de fotos se pide y se vuelve a pedir solo si cambia la firma', () async {
    var pedidos = 0;
    final api = Api(cliente: MockClient((r) async {
      expect(r.url.path, endsWith('/ajax/fotos'));
      expect(r.url.queryParameters['accion'], 'mapa');
      pedidos++;
      return respuestaJson({'ok': true, 'firma': '5', 'fotos': {'7': '/uploads/media/1_ana.jpg', '8': ''}});
    }));
    final f = FotosDeGente.instancia;
    await f.cargar(api);
    expect(f.de(7), '/uploads/media/1_ana.jpg');
    expect(f.de(8), isNull, reason: 'una vacía es «sin foto»');
    expect(f.de(0), isNull);

    f.revisarFirma('5', api);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pedidos, 1, reason: 'misma firma: no se vuelve a pedir');
    f.revisarFirma('6', api);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pedidos, 2);

    f.poner(7, null);
    expect(f.de(7), isNull, reason: 'la propia se quita al momento, sin esperar al sondeo');
  });

  test('el historial llega de la más nueva a la más vieja y se ignoran las vacías', () async {
    final api = Api(cliente: MockClient((r) async {
      expect(r.url.queryParameters['usuario'], '7');
      return respuestaJson({
        'ok': true,
        'fotos': [
          {'id': 2, 'foto': '/uploads/media/2.jpg', 'fecha': '26/10/2026', 'actual': true},
          {'id': 1, 'foto': '/uploads/media/1.jpg', 'fecha': '20/10/2026', 'actual': false},
          {'id': 0, 'foto': ''},
        ],
      });
    }));
    final h = await ServicioFotos(api).historial(7);
    expect(h.map((f) => f.id), [2, 1]);
    expect(h.first.actual, isTrue);
  });

  test('un «ok: false» del servidor es un error con su mensaje', () {
    expect(() => ServicioFotos.exigirOk({'ok': false, 'error': 'Esa imagen no se puede usar'}), throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'Esa imagen no se puede usar')));
  });

  test('el nombre de la foto en el teléfono no lleva barras ni nada raro', () {
    expect(CacheFotos.nombreDe('/uploads/media/17_99_perfil%2012.jpg'), '_uploads_media_17_99_perfil_12.jpg');
  });

  testWidgets('sin foto (o sin poder bajarla) el avatar enseña las iniciales', (t) async {
    CacheFotos.api = null;
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Avatar(id: 7, titulo: 'Ana Pérez', foto: '/uploads/media/1_ana.jpg'))));
    expect(find.text('AP'), findsOneWidget);
    expect(find.byType(FotoDeAvatar), findsOneWidget, reason: 'la foto va encima; mientras no está, se ven las iniciales');

    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Avatar(id: 7, titulo: 'Ana Pérez'))));
    expect(find.byType(FotoDeAvatar), findsNothing);
  });

  testWidgets('el ranking de asistencia pinta la foto del colaborador y, sin ella, sus iniciales', (t) async {
    final e = AsistenciasEstado(Api(cliente: MockClient((_) async => respuestaJson({'ok': true}))));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: FotoColaborador(e: e, foto: '', iniciales: 'JR'))));
    expect(find.text('JR'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: FotoColaborador(e: e, foto: '/uploads/biometria_facial/facial_118_1.jpg?mini=1', iniciales: 'JR'))));
    expect(find.byType(Image), findsOneWidget, reason: 'con foto, la foto (y las iniciales si no carga)');
  });

  testWidgets('el avatar de una persona busca su foto en el mapa y se repinta cuando llega', (t) async {
    CacheFotos.api = null;
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Avatar(id: 7, titulo: 'Ana', usuarioId: 7))));
    expect(find.byType(FotoDeAvatar), findsNothing);
    FotosDeGente.instancia.poner(7, '/uploads/media/1_ana.jpg');
    await t.pump();
    expect(find.byType(FotoDeAvatar), findsOneWidget);
  });

  testWidgets('verFotosDePerfil abre VisorImagenes usando fallback del mapa cuando el historial está vacío', (t) async {
    CacheFotos.api = null;
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true, 'fotos': const []})));
    FotosDeGente.instancia.poner(15, '/colaboradores/9/avatar?v=1');

    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => verFotosDePerfil(ctx, api, 15, 'Carlos Ruiz'),
              child: const Text('Ver'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Ver'));
    await t.pumpAndSettle();

    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(find.text('Carlos Ruiz'), findsOneWidget);
  });

  testWidgets('Burbuja en grupo dispara alTocarAvatar al tocar la foto del colaborador', (t) async {
    CacheFotos.api = null;
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    final m = Mensaje.fromJson(
      mensajeJson(id: 77, usuarioId: 18, esMio: false, contenido: 'Hola')..['autor_nombre'] = 'Luis Gómez',
    );
    int? tocadoId;
    String? tocadoNombre;

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Burbuja(
            mensaje: m,
            api: api,
            esGrupo: true,
            conAvatar: true,
            ultimo: true,
            alTocarAvatar: (id, nombre) {
              tocadoId = id;
              tocadoNombre = nombre;
            },
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('avatar_msg_77')));
    await t.pump();

    expect(tocadoId, 18);
    expect(tocadoNombre, 'Luis Gómez');
  });

  testWidgets('VisorImagenes aplica zoom 2.5x al hacer doble toque y vuelve a 1x al repetir', (t) async {
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);
    await t.pumpWidget(MaterialApp(home: VisorImagenes(imagenes: [MemoryImage(png)], titulo: 'Foto Zoom')));
    await t.pumpAndSettle();

    final viewerFinder = find.byType(InteractiveViewer);
    final ctrl = t.widget<InteractiveViewer>(viewerFinder).transformationController!;
    expect(ctrl.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));

    final center = t.getCenter(viewerFinder);
    await t.tapAt(center);
    await t.pump(const Duration(milliseconds: 50));
    await t.tapAt(center);
    await t.pumpAndSettle();
    expect(ctrl.value.getMaxScaleOnAxis(), closeTo(2.5, 0.05));

    await t.tapAt(center);
    await t.pump(const Duration(milliseconds: 50));
    await t.tapAt(center);
    await t.pumpAndSettle();
    expect(ctrl.value.getMaxScaleOnAxis(), closeTo(1.0, 0.05));
  });
}
