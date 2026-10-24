import 'package:chat_ghm/api/bandeja_avisos.dart';
import 'package:flutter_test/flutter_test.dart';

/// La caja de avisos como WhatsApp (0.7.8): lo que no depende de Android.
void main() {
  test('lo que manda el servidor: en un grupo, quién delante; en un privado, solo el texto', () {
    final g = AvisoDeMensaje.desde({
      'tipo': 'mensaje', 'conv': '9', 'mensaje': '5', 'no_leidos': '3',
      'titulo': 'Ventas Oriente', 'cuerpo': 'Ana: hola', 'autor': 'Ana', 'texto': 'hola', 'grupo': '1',
    });
    expect(g.conv, 9);
    expect(g.mensaje, 5);
    expect(g.noLeidos, 3);
    expect(g.grupo, isTrue);
    expect(g.quien, 'Ana');
    expect(g.linea, 'Ana: hola');

    final p = AvisoDeMensaje.desde({'conv': '4', 'mensaje': '8', 'titulo': 'Luis', 'cuerpo': 'ya voy', 'grupo': '0'});
    expect(p.tipo, 'mensaje', reason: 'sin tipo, un mensaje');
    expect(p.quien, 'Luis', reason: 'en un privado lo dijo quien da nombre al chat');
    expect(p.que, 'ya voy', reason: 'sin el texto suelto, el cuerpo de siempre');
    expect(p.linea, 'ya voy');

    expect(AvisoDeMensaje.desde({'tipo': 'sync', 'conv': '9'}).tipo, 'sync');
  });

  test('cada mensaje se suma al aviso de su chat, y los más viejos se caen pasado el tope', () {
    final h = DateTime(2026, 10, 24, 17);
    var lineas = <LineaDeAviso>[];
    for (var i = 1; i <= 9; i++) {
      lineas = conElNuevo(lineas, LineaDeAviso('Ana', 'm$i', h.add(Duration(minutes: i))));
    }
    expect(lineas, hasLength(7));
    expect(lineas.first.texto, 'm3');
    expect(lineas.last.texto, 'm9', reason: 'el nuevo, al final');
  });

  test('el paquete dice cuántos mensajes y de cuántos chats', () {
    expect(resumenDelPaquete(1, 1), '1 mensaje');
    expect(resumenDelPaquete(4, 1), '4 mensajes');
    expect(resumenDelPaquete(5, 3), '5 mensajes de 3 chats');
  });

  test('la carga del aviso va y vuelve; una rota no revienta', () {
    final c = leerCarga(cargaDelAviso(9, 120, 4));
    expect(c['conv'], 9);
    expect(c['mensaje'], 120);
    expect(c['n'], 4);
    expect(leerCarga(null), isEmpty);
    expect(leerCarga('no es json'), isEmpty);
    expect(leerCarga('[1,2]'), isEmpty);
  });
}
