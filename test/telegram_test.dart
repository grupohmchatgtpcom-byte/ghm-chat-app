import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/ui/avatar.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/tema.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apoyo.dart';

/// El aspecto de Telegram (0.8.0, solo la app).
void main() {
  Conversacion conv(String tipo, String texto) =>
      Conversacion.fromJson({...conversacionJson(id: 1, tipo: tipo, titulo: 'Ventas'), 'ultimo_mensaje_texto': texto});

  test('la vista previa de la lista: en un grupo, quién en azul; en un privado, solo qué', () {
    final g = vistaPrevia(conv('grupo', 'Ana Pérez: el pedido: listo'));
    expect(g.autor, 'Ana Pérez');
    expect(g.texto, 'el pedido: listo', reason: 'se parte por el PRIMER «: »');
    expect(g.mio, isFalse);

    final p = vistaPrevia(conv('privada', 'Ana Pérez: hola'));
    expect(p.autor, isNull, reason: 'en un privado se sabe quién es');
    expect(p.texto, 'hola');

    final m = vistaPrevia(conv('grupo', 'Tú: **listo**'));
    expect(m.autor, 'Tú');
    expect(m.mio, isTrue);
    expect(m.texto, 'listo', reason: 'sin el formato');

    expect(vistaPrevia(conv('grupo', '⚙️ Ana creó el grupo')).autor, isNull);
  });

  testWidgets('en una tanda del grupo, el nombre va en la primera burbuja y el avatar en la última', (tester) async {
    final api = Api();
    final m1 = Mensaje.fromJson(mensajeJson(id: 1, contenido: 'Hola'));
    final m2 = Mensaje.fromJson(mensajeJson(id: 2, contenido: '¿Cómo van?'));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          Burbuja(mensaje: m1, api: api, esGrupo: true, conAvatar: true, primero: true, ultimo: false),
          Burbuja(mensaje: m2, api: api, esGrupo: true, conAvatar: true, primero: false, ultimo: true),
        ]),
      ),
    ));
    expect(find.text('Ana Pérez'), findsOneWidget, reason: 'solo la primera');
    expect(find.byType(Avatar), findsOneWidget, reason: 'solo la última');
    expect(find.textContaining('¿Cómo van?'), findsOneWidget);
  });

  testWidgets('en un privado no hay nombres ni avatares', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Burbuja(mensaje: Mensaje.fromJson(mensajeJson(id: 1, contenido: 'Hola')), api: Api(), esGrupo: false)),
    ));
    expect(find.text('Ana Pérez'), findsNothing);
    expect(find.byType(Avatar), findsNothing);
  });

  test('la burbuja con cola se sale por el lado de quien habla; sin cola, no', () {
    const caja = Rect.fromLTWH(0, 0, 200, 60);
    final ajena = const FormaBurbuja(mia: false).getOuterPath(caja).getBounds();
    expect(ajena.left, lessThan(-5), reason: 'la cola de lo ajeno, a la izquierda');
    final mia = const FormaBurbuja(mia: true).getOuterPath(caja).getBounds();
    expect(mia.right, greaterThan(205), reason: 'la de lo mío, a la derecha');
    final sinCola = const FormaBurbuja(mia: false, cola: false, juntoAbajo: true).getOuterPath(caja).getBounds();
    expect(sinCola.left, closeTo(0, 0.01));
    expect(const FormaBurbuja(mia: true), const FormaBurbuja(mia: true));
  });

  test('una persona tiene el mismo color en su avatar y en su nombre', () {
    for (final id in [1, 2, 3, 7, 35, 103]) {
      expect(colorDeAvatar(id, 'x'), tgAvatarAbajo[indiceDeColor(id, 'x')]);
      expect(indiceDeColor(id, 'x'), id % 7);
    }
  });
}
