import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/mi_aviso_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/mi_aviso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// La tarjeta de `MiAviso::armar` para quien todavía no avisó (`situacion: invitar`).
Map<String, dynamic> tarjetaInvitar({bool casa = true}) => {
      'situacion': 'invitar',
      'titulo': '¿Vas tarde o no puedes venir hoy?',
      'texto': null,
      'sello': null,
      'controles': ['voy_tarde', 'no_voy'],
      'aviso': null,
      'persona': {'nombre': 'Lionel Urrieta', 'cargo': 'Vendedor', 'empresa': 'GHM'},
      'casa': casa,
      'cuenta': 'Caja 1',
      'hoy': '2026-10-22',
      'dia_largo': 'jueves 22 de octubre',
      'ahora': '06:40',
      'entrada': '',
      'entrada_txt': '—',
      'puede_ausencia': true,
      'horas': [
        {'valor': '23:30', 'texto': '11:30 pm'},
        {'valor': 'despues_9', 'texto': 'Después de las 9:00'},
      ],
      'motivos': [
        {'clave': 'transporte', 'etiqueta': 'Transporte', 'frases': ['No pasó el autobús']},
        {'clave': 'salud', 'etiqueta': 'Salud', 'frases': ['Amanecí con fiebre']},
      ],
      'relato_min': 6,
      'relato_max': 300,
    };

void main() {
  group('El aviso del trabajador', () {
    test('sin la cuenta enlazada, la tarjeta no sale y dice por qué', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'tarjeta': null, 'por_que_no': 'Tu usuario no está enlazado…', 'catalogo': {}})));
      final e = MiAvisoEstado(api, miId: 3);
      await e.cargar();
      expect(e.tarjeta, isNull);
      expect(e.porQueNo, 'Tu usuario no está enlazado…');
    });

    test('mandar va con los campos de la web y la tarjeta se pone al día', () async {
      late Map<String, String> campos;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          campos = r.bodyFields;
          return respuestaJson({'ok': true, 'mensaje': 'Listo: RRHH ya tiene tu aviso.', 'detalle': 'Cuando marques…', 'aviso': tarjetaInvitar()..['situacion'] = 'retraso_pendiente'});
        }
        return respuestaJson({'ok': true, 'tarjeta': tarjetaInvitar(), 'por_que_no': null});
      }));
      final e = MiAvisoEstado(api, miId: 3);
      await e.cargar();
      final r = await e.enviar(AvisoEscrito(tipo: 'retraso', motivo: 'transporte', relato: 'No pasó el autobús', llegaAprox: '08:30'));
      expect(r.ok, isTrue);
      expect(r.mensaje, 'Listo: RRHH ya tiene tu aviso.');
      expect(campos['tipo'], 'retraso');
      expect(campos['motivo'], 'transporte');
      expect(campos['llega_aprox'], '08:30');
      expect(campos['clave_cliente'], isNotEmpty);
      expect(campos.containsKey('confirmo_identidad'), isFalse);
      expect(e.tarjeta?['situacion'], 'retraso_pendiente');
    });

    test('sin señal queda en el teléfono y sale después con la hora en que se escribió, sin duplicarse', () async {
      var conRed = false;
      final enviados = <Map<String, String>>[];
      final api = Api(cliente: MockClient((r) async {
        if (!conRed) return http.Response('<!DOCTYPE html>', 200, headers: {'content-type': 'text/html; charset=utf-8'});
        if (r.method == 'POST') {
          enviados.add(r.bodyFields);
          return respuestaJson({'ok': true, 'mensaje': 'Listo', 'aviso': tarjetaInvitar()});
        }
        return respuestaJson({'ok': true, 'tarjeta': tarjetaInvitar()});
      }));
      final local = AlmacenEnMemoria();
      final e = MiAvisoEstado(api, local: local, miId: 3);
      final r = await e.enviar(AvisoEscrito(tipo: 'ausencia', motivo: 'salud', relato: 'Amanecí con fiebre'));
      expect(r.sinSenal, isTrue);
      expect(e.pendiente, isNotNull);

      // Otra vez, con señal: sale lo guardado con su escrito_en.
      conRed = true;
      final otra = MiAvisoEstado(api, local: local, miId: 3);
      await otra.cargar();
      expect(enviados.single['tipo'], 'ausencia');
      expect(enviados.single['escrito_en'], matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));
      expect(otra.pendiente, isNull);
    });

    test('anular trae «Deshacer»', () async {
      late Map<String, String> campos;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          campos = r.bodyFields;
          return respuestaJson({'ok': true, 'mensaje': 'Aviso anulado.', 'deshacer': 'tok123', 'aviso': tarjetaInvitar()});
        }
        return respuestaJson({
          'ok': true,
          'tarjeta': tarjetaInvitar()
            ..['controles'] = ['cambiar', 'ya_no_voy_tarde']
            ..['aviso'] = {'id': 5, 'version': 3, 'tipo': 'retraso', 'motivo': 'transporte', 'relato': 'x', 'llega_aprox': '08:30', 'origen': 'trabajador', 'estado': 'pendiente'},
        });
      }));
      final e = MiAvisoEstado(api, miId: 3);
      await e.cargar();
      final r = await e.anular();
      expect(campos['version'], '3');
      expect(r.deshacer, 'tok123');
    });
  });

  group('La pantalla del aviso', () {
    Future<void> abrir(WidgetTester tester, Map<String, dynamic> respuesta) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson(respuesta)));
      final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
        ..arranque = Arranque.fromJson({'usuario': {'id': 3, 'nombre': 'Lionel'}, 'permisos': {}, 'herramientas_propias': []});
      await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiAvisoPantalla())));
      await tester.pumpAndSettle();
    }

    testWidgets('un domingo dice que no hay nada que avisar', (tester) async {
      await abrir(tester, {'ok': true, 'tarjeta': null, 'por_que_no': 'Hoy es domingo: no hay jornada de la que avisar.'});
      expect(find.text('Hoy es domingo: no hay jornada de la que avisar.'), findsOneWidget);
    });

    testWidgets('el formulario pide lo que falta y enseña cómo lo verá RRHH', (tester) async {
      await abrir(tester, {'ok': true, 'tarjeta': tarjetaInvitar(casa: false)});
      expect(find.text('Voy tarde'), findsOneWidget);
      expect(find.text('Hoy no voy'), findsOneWidget);
      await tester.tap(find.text('Voy tarde'));
      await tester.pumpAndSettle();

      expect(find.text('Confirma quién eres'), findsOneWidget, reason: 'una cuenta que no casa con la ficha confirma por quién avisa');
      // Cada control se trae a la vista antes de tocarlo: el botón de abajo tapa lo que queda debajo de la lista.
      Future<void> tocar(String texto) async {
        await tester.ensureVisible(find.text(texto));
        await tester.pump();
        await tester.tap(find.text(texto));
        await tester.pump();
      }

      await tocar('Sí, soy Lionel Urrieta');
      expect(find.text('Elige por qué'), findsOneWidget);
      await tocar('Transporte');
      expect(find.text('Escribe qué pasó'), findsOneWidget);
      await tocar('No pasó el autobús');
      expect(find.text('Enviar aviso a RRHH'), findsOneWidget);
      expect(find.text('Lionel Urrieta · llega tarde · caso transporte'), findsOneWidget);
      // «Después de las 9:00» sale siempre (las medias horas dependen de la hora del teléfono).
      await tocar('Después de las 9:00');
      expect(find.text('Lionel Urrieta · llega tarde (después de las 9:00) · caso transporte'), findsOneWidget);
      expect(find.textContaining('tu entrada queda para que RRHH la apruebe'), findsOneWidget);
    });
  });
}
