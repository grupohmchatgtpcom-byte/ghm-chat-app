import 'dart:async';
import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Contar un conteo entre varias pantallas (app 0.9.40, 16 nov 2026), contra `App\Conteos\GuardadoDeLineas` del servidor
// (`ConteoEnVariasPantallasTest`, e87640ed): el guardado lleva la `revision` vista y qué se tocó, agregó y quitó; si otra
// pantalla guardó en medio, la respuesta viene `fusionado` con la lista al día, que se adopta antes de tomar la revisión.

Map<String, dynamic> linea(int v, String nombre, {num? contado, bool foto = true, String observacion = '', num sistema = 5}) => {
      'product_id': v + 1000,
      'variation_id': v,
      'system_qty_snapshot': sistema,
      'counted_qty': contado,
      'observacion': observacion,
      'fotos': foto ? ['inventory_count/f$v.jpg'] : <String>[],
      'nombre': nombre,
      'sku': 'SKU-$v',
      'unidad': 'Und',
      'precio': 10,
      'imagen': '/uploads/img/p$v.jpg',
      'miniaturas': <Map<String, dynamic>>[],
    };

Map<String, dynamic> contarJson(List<Map<String, dynamic>> lineas, {int? revision = 5}) => {
      'success': true,
      'puede_crear': true,
      'conteo': {
        'id': 61,
        'numero': 'Conteo #61',
        'ubicacion_id': 4,
        'tienda': 'GHMOIL',
        'cuenta_por_empaque': false,
        'notas': '',
        'supervisor': 'Ana Pérez',
        'es_mio': true,
        if (revision != null) 'revision': revision,
        'lineas': lineas,
      },
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
      ],
      'bloqueo': null,
    };

/// Un servidor de mentira: [guardar] contesta cada guardado y [alDia] cada «ponerse al día». Anota lo que se le pidió.
class Servidor {
  Servidor(this.lineas, {this.revision = 5});

  List<Map<String, dynamic>> lineas;
  int? revision;
  final guardados = <Map<String, dynamic>>[];
  final pedidas = <http.Request>[];
  Future<Map<String, dynamic>> Function(Map<String, dynamic> cuerpo)? guardar;
  Map<String, dynamic> Function(http.Request r)? alDia;

  late final api = Api(cliente: MockClient((r) async {
    pedidas.add(r);
    final p = r.url.path;
    if (p.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson(lineas, revision: revision));
    if (p.endsWith('/inventory-counts')) {
      final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
      guardados.add(cuerpo);
      final g = guardar;
      if (g != null) return respuestaJson(await g(cuerpo));
      final rev = revision;
      if (rev != null) revision = rev + 1;
      return respuestaJson({'success': true, 'inventory_count_id': 61, 'revision': revision, 'fusionado': false});
    }
    if (p.endsWith('/inventory-counts/61/al-dia')) {
      final a = alDia;
      return respuestaJson(a != null ? a(r) : {'success': true, 'abierto': true, 'revision': revision});
    }
    if (p.endsWith('/mi-panel/conteos/61/accion')) return respuestaJson({'success': true, 'msg': 'Conteo enviado a revisión.'});
    return respuestaJson({'success': true});
  }));

  Iterable<http.Request> get delAlDia => pedidas.where((r) => r.url.path.endsWith('/al-dia'));
}

void main() {
  group('guardar con la revisión', () {
    test('manda la revisión vista y qué se tocó, agregó y quitó desde lo último que tiene el sistema', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3), linea(502, 'Grasa', contado: 2)]);
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      expect(e.entreVarios, isTrue);
      e.poner(e.lineaDe(501)!, 4);
      e.agregar(LineaConteo.deProducto({'product_id': 1503, 'variation_id': 503, 'name': 'Filtro', 'qty_available': 1}, 1));
      expect(await e.guardarYa(), isTrue);
      final g = s.guardados.single;
      expect(g['revision'], 5);
      expect(g['tocadas'], unorderedEquals([501, 503]));
      expect(g['nuevas'], [503]);
      expect(g['quitadas'], isEmpty);
      expect(g.containsKey('lista'), isFalse, reason: 'sin `lista`, la forma de Mi panel y la app');
      expect(e.sucio, isFalse);

      // Lo guardado pasa a ser la base, con la revisión nueva.
      e.quitar(e.lineaDe(502)!);
      expect(await e.guardarYa(), isTrue);
      expect(s.guardados.last['revision'], 6);
      expect(s.guardados.last['tocadas'], isEmpty);
      expect(s.guardados.last['quitadas'], [502]);
      e.dispose();
    });

    test('cambiar solo el orden de las fotos no es tocar la línea; la observación con espacios tampoco', () async {
      final s = Servidor([
        {...linea(501, 'Aceite', contado: 3), 'fotos': ['inventory_count/a.jpg', 'inventory_count/b.jpg'], 'observacion': 'golpeado'},
        linea(502, 'Grasa', contado: 2),
      ]);
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      final l = e.lineaDe(501)!;
      final a = l.fotos.first;
      e.quitarFoto(l, a);
      e.agregarFoto(l, a);
      e.ponerObservacion(l, '  golpeado ');
      e.poner(e.lineaDe(502)!, 7);
      expect(await e.guardarYa(), isTrue);
      expect(s.guardados.single['tocadas'], [502]);
      e.dispose();
    });

    test('un servidor de antes (sin `revision`) guarda como siempre: sin revisión y sin ponerse al día', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3)], revision: null);
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      expect(e.entreVarios, isFalse);
      e.poner(e.lineas.single, 4);
      expect(await e.guardarYa(), isTrue);
      expect(s.guardados.single.containsKey('revision'), isFalse);
      expect(await e.sincronizar(), isFalse);
      expect(s.delAlDia, isEmpty);
      e.dispose();
    });

    test('un conteo nuevo no manda revisión; al nacer toma la que le da el servidor', () async {
      final guardados = <Map<String, dynamic>>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/conteos/contar')) {
          return respuestaJson({'success': true, 'conteo': null, 'ubicaciones': [{'id': 4, 'nombre': 'GHMOIL', 'tienda': 'GHMOIL'}]});
        }
        if (r.url.path.endsWith('/inventory-counts')) {
          guardados.add(jsonDecode(r.body) as Map<String, dynamic>);
          return respuestaJson({'success': true, 'inventory_count_id': 62, 'revision': guardados.length, 'fusionado': false});
        }
        return respuestaJson({'success': true, 'items': []});
      }));
      final e = ConteoContarEstado(api: api);
      await e.abrir();
      e.empezarEn(e.ubicaciones.single);
      e.agregar(LineaConteo.deProducto({'product_id': 1, 'variation_id': 501, 'name': 'Aceite', 'qty_available': 5}, 2));
      expect(await e.guardarYa(), isTrue);
      expect(guardados.single.containsKey('revision'), isFalse);
      expect(guardados.single['nuevas'], [501]);
      expect(e.entreVarios, isTrue);
      e.poner(e.lineas.single, 3);
      expect(await e.guardarYa(), isTrue);
      expect(guardados.last['revision'], 1);
      expect(guardados.last['tocadas'], [501]);
      expect(guardados.last['nuevas'], isEmpty);
      e.dispose();
    });
  });

  group('fundido con lo de otra pantalla', () {
    test('adopta la lista al día ANTES de tomar la revisión: lo de la otra se queda y el siguiente guardado no lo borra', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3)]);
      s.guardar = (c) async => {
            'success': true,
            'inventory_count_id': 61,
            'revision': 8,
            'fusionado': true,
            'lineas': [linea(501, 'Aceite', contado: 3), linea(503, 'Filtro', contado: 5), linea(504, 'Liga de freno', contado: 9)],
            'choques': [
              {'variation_id': 503, 'nombre': 'Filtro', 'aqui': 2, 'alla': 5},
            ],
          };
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      e.agregar(LineaConteo.deProducto({'product_id': 1503, 'variation_id': 503, 'name': 'Filtro', 'qty_available': 1}, 2));
      expect(await e.guardarYa(), isTrue);
      expect(s.guardados.single['nuevas'], [503]);
      expect(e.lineas.map((l) => l.variationId), unorderedEquals([501, 503, 504]), reason: 'la liga la contó otra pantalla');
      expect(e.lineaDe(503)!.contado, 5, reason: 'el choque: quedó lo de allá');
      expect(e.lineaDe(504)!.contado, 9);
      expect(e.sucio, isFalse, reason: 'no queda nada por guardar');
      expect(e.tomarAvisoDeOtra(), 'De otra pantalla: +1 producto.');
      expect(e.tomarAvisoDeOtra(), '', reason: 'el aviso se da una vez');
      expect(e.choques.single.nombre, 'Filtro');
      expect(e.choques.single.aqui, 2);
      expect(e.choques.single.alla, 5);

      s.guardar = null;
      s.revision = 8;
      e.poner(e.lineaDe(501)!, 4);
      expect(await e.guardarYa(), isTrue);
      final g = s.guardados.last;
      expect(g['revision'], 8);
      expect(g['tocadas'], [501], reason: 'la liga y el filtro son de la base: no se mandan como tocados');
      expect(g['quitadas'], isEmpty);
      expect((g['lines'] as List).map((l) => (l as Map)['variation_id']), unorderedEquals([501, 503, 504]));
      expect(e.choques, hasLength(1), reason: 'los choques no se van solos');
      e.olvidarChoques();
      expect(e.choques, isEmpty);
      e.dispose();
    });

    test('lo que se tocó mientras viajaba el guardado se respeta y sale en el siguiente', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3), linea(502, 'Grasa', contado: 2)]);
      final respuesta = Completer<Map<String, dynamic>>();
      s.guardar = (c) => respuesta.future;
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      e.poner(e.lineaDe(502)!, 6);
      final enCurso = e.guardarYa();
      await Future<void>.delayed(Duration.zero);
      e.poner(e.lineaDe(501)!, 10);
      respuesta.complete({
        'success': true,
        'inventory_count_id': 61,
        'revision': 9,
        'fusionado': true,
        // Otra pantalla puso el aceite en 7; la grasa entró con lo de esta.
        'lineas': [linea(501, 'Aceite', contado: 7), linea(502, 'Grasa', contado: 6)],
        'choques': [],
      });
      s.guardar = null;
      s.revision = 9;
      expect(await enCurso, isTrue);
      expect(e.lineaDe(501)!.contado, 10, reason: 'tocado mientras viajaba: se respeta');
      expect(e.sucio, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final g = s.guardados.last;
      expect(s.guardados, hasLength(2), reason: 'sale solo otro guardado');
      expect(g['revision'], 9);
      expect(g['tocadas'], [501], reason: 'la grasa ya está en el sistema como la dejó esta pantalla');
      expect(g['nuevas'], isEmpty);
      expect(e.lineaDe(502)!.contado, 6);
      e.dispose();
    });
  });

  group('ponerse al día', () {
    test('trae lo de otra pantalla sin guardar, quita lo que se quitó allá y respeta lo que aquí está por guardar', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3), linea(502, 'Grasa', contado: 2), linea(503, 'Filtro', contado: 1)]);
      s.alDia = (r) => {
            'success': true,
            'abierto': true,
            'revision': 7,
            'lineas': [linea(501, 'Aceite', contado: 8), linea(504, 'Liga', contado: 1)],
            'por_contar': {'mas': 3, 'menos': 1},
          };
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      e.poner(e.lineaDe(503)!, 4); // por guardar
      final aceite = e.lineaDe(501)!;
      expect(await e.sincronizar(), isTrue);
      final r = s.delAlDia.single;
      expect(r.url.queryParameters['revision'], '5');
      expect(r.method, 'GET');
      expect(identical(e.lineaDe(501), aceite), isTrue, reason: 'la misma línea, con los valores del sistema (una hoja puede tenerla)');
      expect(aceite.contado, 8);
      expect(e.lineaDe(502), isNull, reason: 'la quitaron en otra pantalla y aquí no se tocó');
      expect(e.lineaDe(503)!.contado, 4, reason: 'aquí estaba por guardar: se queda');
      expect(e.lineaDe(504), isNotNull);
      expect(e.deLaTienda, 4);
      expect(e.tomarAvisoDeOtra(), 'De otra pantalla: +1 producto, se quitó 1.');
      expect(e.sucio, isTrue, reason: 'el filtro sigue por guardar');
      await e.guardarYa();
      expect(s.guardados.single['revision'], 7);
      expect(s.guardados.single['tocadas'], [503]);
      expect(s.guardados.single['nuevas'], [503], reason: 'el sistema ya no lo tiene');
      e.dispose();
    });

    test('sin cambios no trae nada; si el conteo se terminó en otro sitio, se cierra', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3)]);
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      expect(await e.sincronizar(), isFalse);
      expect(e.lineas, hasLength(1));
      expect(e.sucio, isFalse);
      s.alDia = (r) => {'success': true, 'abierto': false, 'revision': 6};
      expect(await e.sincronizar(), isFalse);
      expect(e.etapa, EtapaContar.cerrado);
      e.dispose();
    });

    test('con una respuesta vieja (salió un guardado mientras tanto) no adopta nada', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3)]);
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      s.alDia = (r) {
        // Mientras la pregunta viaja, se guarda algo (la revisión cambia antes de que vuelva).
        return {'success': true, 'abierto': true, 'revision': 6, 'lineas': [linea(501, 'Aceite', contado: 99)]};
      };
      final sinc = e.sincronizar();
      e.poner(e.lineas.single, 4);
      await e.guardarYa();
      expect(await sinc, isFalse);
      expect(e.lineas.single.contado, 4);
      e.dispose();
    });

    test('terminar: si al ponerse al día llegó algo de otra pantalla, pide revisar y no termina', () async {
      final s = Servidor([linea(501, 'Aceite', contado: 3)]);
      s.alDia = (r) => {'success': true, 'abierto': true, 'revision': 6, 'lineas': [linea(501, 'Aceite', contado: 3), linea(502, 'Grasa', contado: 2)]};
      final e = ConteoContarEstado(api: s.api, id: 61);
      await e.abrir();
      expect(await e.terminar(), ConteoContarEstado.textoLlegoDeOtra);
      expect(e.lineaDe(502), isNotNull);
      expect(s.pedidas.where((r) => r.url.path.endsWith('/accion')), isEmpty);

      s.alDia = null;
      s.revision = 6;
      expect(await e.terminar(), isNull);
      expect(e.etapa, EtapaContar.terminado);
      e.dispose();
    });
  });

  test('recuperar lo del teléfono no quita lo que el sistema tiene de más', () async {
    final local = AlmacenEnMemoria();
    final s = Servidor([linea(501, 'Aceite', contado: 3), linea(502, 'Grasa', contado: 2)]);
    await local.guardar('u3_conteo_c61', jsonEncode({
      'v': 1,
      't': DateTime.now().millisecondsSinceEpoch,
      'id': 61,
      'marca': '',
      'ubicacion': {'id': 4, 'nombre': 'GHMOIL', 'tienda': 'GHMOIL'},
      'notas': '',
      'lineas': [
        {'product_id': 1501, 'variation_id': 501, 'sistema': 5, 'contado': 9, 'observacion': '', 'fotos': [{'path': 'inventory_count/f501.jpg', 'fecha': ''}], 'nombre': 'Aceite'},
      ],
    }));
    final e = ConteoContarEstado(api: s.api, local: local, miId: 3, id: 61);
    await e.abrir();
    expect(e.borrador, isNotNull);
    e.recuperarBorrador();
    expect(e.lineaDe(501)!.contado, 9);
    expect(e.lineaDe(502), isNotNull, reason: 'la grasa (contada después, o en otra pantalla) se queda');
    await e.guardarYa();
    expect(s.guardados.single['tocadas'], [501]);
    expect(s.guardados.single['quitadas'], isEmpty);
    e.dispose();
  });

  group('la pantalla', () {
    void telefono(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('el choque sale en una nota que no se va sola, y cada 20 s se pone al día', (tester) async {
      telefono(tester);
      final s = Servidor([linea(501, 'Aceite', contado: 3)]);
      s.guardar = (c) async => {
            'success': true,
            'inventory_count_id': 61,
            'revision': 6,
            'fusionado': true,
            'lineas': [linea(501, 'Aceite', contado: 4)],
            'choques': [
              {'variation_id': 501, 'nombre': 'Aceite', 'aqui': null, 'alla': 4},
            ],
          };
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: s.api, id: 61)));
      await tester.pumpAndSettle();
      // Un guardado que vuelve fundido, con un choque.
      await tester.tap(find.descendant(of: find.byKey(const ValueKey(501)), matching: find.text('+')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(s.guardados, hasLength(1));
      expect(s.guardados.single['revision'], 5);
      expect(find.text('Un producto ya estaba contado en otra pantalla'), findsOneWidget);
      expect(find.textContaining('«Aceite»: allá lo contaron con 4.'), findsOneWidget);
      expect(s.delAlDia, isEmpty);
      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(s.delAlDia.single.url.queryParameters['revision'], '6', reason: 'cada 20 s, con la revisión que se adoptó');
      expect(find.text('Un producto ya estaba contado en otra pantalla'), findsOneWidget, reason: 'no se va sola');
      await tester.tap(find.byKey(const ValueKey('cc_choques_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Un producto ya estaba contado en otra pantalla'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
