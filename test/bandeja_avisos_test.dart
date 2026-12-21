import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/agenda_offline.dart';
import 'package:chat_ghm/api/bandeja_avisos.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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

  test('agenda_alarma: configuración de canal v2 continuo, clave canónica y deduplicación en el mismo minuto', () {
    final tmpDir = Directory.systemTemp.createTempSync('ghm_bandeja_agenda_');
    addTearDown(() {
      RegistroAlarmasAgenda.limpiarParaPruebas();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });
    RegistroAlarmasAgenda.archivoDePrueba = File('${tmpDir.path}/alarmas_vistas.json');

    final det = AlarmasAgenda.detallesAlarmaAndroid();
    expect(det.channelId, 'agenda_alarmas_v2');
    expect(det.importance, Importance.max);
    expect(det.priority, Priority.max);
    expect(det.category, AndroidNotificationCategory.alarm);
    expect(det.fullScreenIntent, isTrue);
    expect(det.timeoutAfter, 90000);
    expect(det.additionalFlags?.toList(), [4]);
    expect((det.sound as RawResourceAndroidNotificationSound).sound, 'timbre_ruta');
    expect(det.actions?.first.title, '🔕 Apagar / Ver');

    final clave = AlarmasAgenda.armarClaveAlarma(
      entradaId: 45,
      fecha: '2026-12-21',
      horaInicio: '8:00',
      offsetMin: 0,
    );
    expect(clave, '45_2026-12-21_08:00_0');

    final push = AlarmaDeAgenda.desde({
      'tipo': 'agenda_alarma',
      'titulo': '⏰ Llamar proveedor',
      'cuerpo': 'Es la hora (8:00 AM) · Oficina',
      'agenda_id': '45',
      'clave_alarma': clave,
    });
    expect(push.agendaId, 45);
    expect(push.claveAlarma, clave);
    expect(push.titulo, '⏰ Llamar proveedor');

    final t0 = DateTime(2026, 12, 21, 8, 0, 5);
    // 1. Si ya está activa en la barra de notificaciones (alarma local offline), evita sonar dos veces.
    expect(
      RegistroAlarmasAgenda.yaSonoReciente(
        claveAlarma: clave,
        agendaId: 45,
        payloadsActivos: [jsonEncode({'agenda_id': 45, 'clave_alarma': clave})],
        ahora: t0,
      ),
      isTrue,
    );

    // 2. Si el usuario ya apagó la alarma local hace 20 s y llega el push del cron, tampoco vuelve a sonar.
    expect(RegistroAlarmasAgenda.yaSonoReciente(claveAlarma: clave, agendaId: 45, ahora: t0), isFalse);
    RegistroAlarmasAgenda.registrar(clave, ahora: t0);
    expect(
      RegistroAlarmasAgenda.yaSonoReciente(
        claveAlarma: clave,
        agendaId: 45,
        ahora: t0.add(const Duration(seconds: 35)),
      ),
      isTrue,
    );

    // 3. Pasada la ventana de deduplicación (> 2 min) o con otra clave distinta, sí permite sonar.
    expect(
      RegistroAlarmasAgenda.yaSonoReciente(
        claveAlarma: '45_2026-12-21_08:15_0',
        agendaId: 45,
        ahora: t0.add(const Duration(seconds: 10)),
      ),
      isFalse,
    );
    expect(
      RegistroAlarmasAgenda.yaSonoReciente(
        claveAlarma: clave,
        agendaId: 45,
        ahora: t0.add(const Duration(minutes: 4)),
      ),
      isFalse,
    );
  });
}
