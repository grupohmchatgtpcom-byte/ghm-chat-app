import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/modelos/conteo.dart';
import 'package:chat_ghm/modelos/util.dart';
import 'package:chat_ghm/pantallas/conteo_herramienta.dart';
import 'package:chat_ghm/pantallas/conteo_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Ayudar a contar el conteo abierto de otro (app 0.9.40, 16 nov 2026), contra `App\Conteos\Ayuda` del servidor
// (`ConteoAyudarAOtroTest`, f709b55a): «De otros» aparte de los propios, «Ayudar a contar» abre contar con `ayudar=1`, cada
// guardado de quien solo ayuda lleva `ayudar`, y terminar le toca al dueño.

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

const zoar = {'id': 7, 'nombre': 'Zoar Rollings', 'productos': 40, 'dueno': true};
const pedro = {'id': 3, 'nombre': 'Pedro Pérez', 'productos': 3, 'dueno': false};

Map<String, dynamic> linea(int v, String nombre, {num? contado = 2}) => {
      'product_id': v + 1000,
      'variation_id': v,
      'system_qty_snapshot': 5,
      'counted_qty': contado,
      'observacion': '',
      'fotos': ['inventory_count/f$v.jpg'],
      'miniaturas': <Map<String, dynamic>>[],
      'nombre': nombre,
      'sku': 'SKU-$v',
      'unidad': 'Und',
      'precio': 10,
    };

Map<String, dynamic> contarJson({bool soloAyuda = true, List<Map<String, dynamic>> contando = const [zoar, pedro]}) => {
      'success': true,
      'puede_crear': true,
      'conteo': {
        'id': 72,
        'numero': 'Conteo #72',
        'ubicacion_id': 4,
        'tienda': 'GHMOIL',
        'cuenta_por_empaque': false,
        'notas': 'Del depósito',
        'supervisor': 'Zoar Rollings',
        'es_mio': !soloAyuda,
        'solo_ayuda': soloAyuda,
        'contando': contando,
        'revision': 4,
        'lineas': [linea(501, 'Aceite 20W50')],
      },
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
      ],
      'bloqueo': null,
    };

/// Una tarjeta de `ConteoEnMiPanel::tarjeta` en «Contando».
Map<String, dynamic> tarjeta(int id, {bool esMio = true, bool ayudo = false, bool puedeAyudar = false, List<Map<String, dynamic>> contando = const [zoar]}) => {
      'id': id,
      'numero': 'Conteo #$id',
      'tienda': id == 70 ? 'EL REY' : 'GHMOIL',
      'ubicacion_id': 4,
      'supervisor': esMio ? 'Ana Pérez' : 'Zoar Rollings',
      'fecha': '16/11/2026 9:10 am',
      'hace': 'hace 1 h',
      'fase': {'numero': 1, 'nombre': 'Conteo', 'color': 'warning'},
      'estado': {'clave': 'abierto', 'texto': 'Contando', 'color': 'warning', 'detalle': ''},
      'productos': 3,
      'faltante_u': 0,
      'sobrante_u': 0,
      'monto_faltante': 0,
      'monto_sobrante': 0,
      'neta': 0,
      'por_contar': {'mas': 0, 'menos': 0},
      'lider': 'Luis Gómez',
      'es_mio': esMio,
      'por_hacer': esMio,
      'contando': contando,
      'ayudo': ayudo,
      'puede_ayudar': puedeAyudar,
      'acciones': [
        {'clave': 'continuar', 'etiqueta': '✏️ Continuar el conteo', 'estilo': 'principal', 'enlace': '/chat/mi-panel/conteos/contar/$id', 'pide_texto': false},
      ],
      'link': '/inventory-counts/$id',
    };

Map<String, dynamic> deOtro(int id, {bool ayudo = false, List<String> tambien = const []}) => {
      'id': id,
      'numero': 'Conteo #$id',
      'tienda': 'TECNOGHM',
      'dueno': 'María López',
      'ayudo': ayudo,
      'tambien_ayudan': tambien,
      'contando': const [],
      'guardado_hace': 'hace 5 min',
      'lineas': 20,
      'listos': 12,
      'sin_cantidad': 6,
      'sin_foto': 2,
    };

Map<String, dynamic> panelJson({String q = ''}) => {
      'ok': true,
      'titulo': 'Conteo de inventario',
      'vistas': [
        {'clave': 'contando', 'nombre': 'Contando', 'ayuda': ''},
        {'clave': 'revision', 'nombre': 'Revisión de la tienda', 'ayuda': ''},
      ],
      'fases': [
        {'numero': 1, 'nombre': 'Conteo'},
      ],
      'puede_crear': true,
      'vista': 'contando',
      'conteos': {'contando': 2, 'revision': 0},
      'items': [
        tarjeta(70),
        tarjeta(71, esMio: false, ayudo: true, contando: const [zoar, pedro]),
      ],
      'de_otros': [deOtro(73, tambien: ['Luis Gómez']), deOtro(71, ayudo: true)],
      'mas': false,
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL'},
      ],
    };

void main() {
  group('el estado', () {
    test('desde «Ayudar» se abre con ayudar=1; cada guardado lleva `ayudar` y terminar le toca al dueño', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteos/contar/72')) return respuestaJson(contarJson());
        if (p.endsWith('/inventory-counts')) {
          return respuestaJson({
            'success': true,
            'inventory_count_id': 72,
            'revision': 6,
            'fusionado': true,
            'lineas': [linea(501, 'Aceite 20W50', contado: 3)],
            'contando': [zoar, {...pedro, 'productos': 4}],
            'choques': [],
          });
        }
        if (p.endsWith('/inventory-counts/72/al-dia')) {
          return respuestaJson({'success': true, 'abierto': true, 'revision': 7, 'lineas': [linea(501, 'Aceite 20W50', contado: 3)], 'contando': [zoar]});
        }
        return respuestaJson({'success': true});
      }));
      final e = ConteoContarEstado(api: api, id: 72, ayudar: true);
      await e.abrir();
      expect(pedidas.first.url.queryParameters['ayudar'], '1');
      expect(e.soloAyuda, isTrue);
      expect(e.aQuienSeAyuda, 'Zoar Rollings');
      expect(e.contando, hasLength(2));

      e.poner(e.lineas.single, 3);
      expect(await e.guardarYa(), isTrue);
      final g = jsonDecode(pedidas.lastWhere((r) => r.url.path.endsWith('/inventory-counts')).body) as Map<String, dynamic>;
      expect(g['ayudar'], 1, reason: 'sin la marca el servidor no deja guardar en el conteo de otro');
      expect(g['revision'], 4);
      expect(aInt(e.contando.last['productos']), 4, reason: 'el guardado fundido trae quiénes cuentan');

      expect(await e.terminar(), 'Terminar este conteo le toca a Zoar Rollings.');
      expect(pedidas.where((r) => r.url.path.endsWith('/accion')), isEmpty);

      await e.sincronizar();
      expect(e.contando, hasLength(1), reason: 'al ponerse al día también');
      e.dispose();
    });

    test('sin «Ayudar» no se manda ayudar=1; el dueño guarda sin la marca', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/mi-panel/conteos/contar/72')) return respuestaJson(contarJson(soloAyuda: false, contando: const [zoar]));
        return respuestaJson({'success': true, 'inventory_count_id': 72, 'revision': 5, 'fusionado': false});
      }));
      final e = ConteoContarEstado(api: api, id: 72);
      await e.abrir();
      expect(pedidas.first.url.queryParameters.containsKey('ayudar'), isFalse);
      expect(e.soloAyuda, isFalse);
      e.poner(e.lineas.single, 3);
      await e.guardarYa();
      expect((jsonDecode(pedidas.last.body) as Map).containsKey('ayudar'), isFalse);
      e.dispose();
    });

    test('quién cuenta, en la tarjeta y en la hoja', () {
      expect(quienCuentaConteo(tarjeta(70)), 'Contó Ana Pérez');
      expect(quienCuentaConteo(tarjeta(71, esMio: false, contando: const [zoar, pedro])), 'Cuentan Zoar Rollings, Pedro Pérez');
      expect(loContaronConteo({'contando': const [zoar]}), '', reason: 'con uno solo no se dice');
      expect(loContaronConteo({'contando': const [zoar, pedro]}), 'Zoar Rollings (40), Pedro Pérez (3)');
      expect(ayudaDeLaTarjeta(tarjeta(70)), isNull, reason: 'el propio lleva su paso');
      expect(ayudaDeLaTarjeta(tarjeta(71, esMio: false, ayudo: true))?.sigo, isTrue);
      expect(ayudaDeLaTarjeta(tarjeta(71, esMio: false, puedeAyudar: true))?.sigo, isFalse);
      expect(ayudaDeLaTarjeta({...tarjeta(71, esMio: false, ayudo: true), 'estado': {'clave': 'pendiente_aprobacion'}}), isNull,
          reason: 'solo en uno abierto');
    });
  });

  group('las pantallas', () {
  testWidgets('la hoja: «Lo contaron» con cada uno, y la línea en blanco dice «Sin contar», no «contó 0 · Exacto»', (tester) async {
    telefono(tester);
    Map<String, dynamic> lineaDelDetalle(int id, String producto, {num? contado, bool sinContar = false}) => {
          'id': id,
          'producto': producto,
          'imagen': null,
          'sku': 'SKU-$id',
          'unidad': 'Und',
          'sistema': 5,
          'contado_supervisor': contado ?? 0,
          'diferencia_supervisor': contado == null ? 0 : contado - 5,
          'sin_contar': sinContar,
          'contado': contado,
          'diferencia': contado == null ? 0 : contado - 5,
          'corregida': false,
          'precio': 10,
          'monto': 0,
          'caja': contado == null || contado == 5 ? 'exacto' : 'faltante',
          'puede_quitar': false,
          'observacion': '',
          'obs_operaciones': '',
          'editado_por': null,
          'editado_at': null,
          'fotos': [],
        };
    final detalle = {
      'success': true,
      ...tarjeta(71, esMio: false, ayudo: true, contando: const [zoar, pedro]),
      'notas': '',
      'lineas': [lineaDelDetalle(900, 'Aceite 20W50', contado: 3), lineaDelDetalle(901, 'Grasa de litio', sinContar: true)],
      'totales': {'productos': 2, 'faltante_u': 2, 'sobrante_u': 0, 'monto_faltante': 20, 'monto_sobrante': 0, 'neta': -20, 'faltantes': 1, 'sobrantes': 0, 'exactos': 0, 'deuda': 20},
      'flujo': {'creado': '16/11/2026 9:00 am', 'supervisor': 'Zoar Rollings', 'responsable': 'Luis Gómez'},
      'historial': [],
      'puede_editar_cantidad': false,
      'exactos_libres': [],
      'puede_eliminar': false,
      'sin_lider': false,
      'aviso_lider': null,
    };
    final api = Api(cliente: MockClient((r) async => respuestaJson(detalle)));
    await tester.pumpWidget(MaterialApp(home: ConteoDetallePantalla(api: api, id: 71)));
    await tester.pumpAndSettle();
    final hoja = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Lo contaron'), 250, scrollable: hoja);
    expect(find.text('Zoar Rollings (40), Pedro Pérez (3)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Grasa de litio'), 250, scrollable: hoja);
    await tester.pumpAndSettle();
    expect(find.text('Sistema 5 · sin contar'), findsOneWidget);
    expect(find.text('Sin contar'), findsOneWidget);
    expect(find.text('Sistema 5 · contó 3'), findsOneWidget);
    expect(find.text('Falta 2'), findsWidgets);
    expect(find.text('Sistema 5 · contó 0'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

    testWidgets('«Contando»: los míos primero, «De otros» aparte y sin repetir, y «Ayudar a contar» abre con ayudar=1', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteos/inicio') || p.endsWith('/mi-panel/conteos/datos')) return respuestaJson(panelJson());
        if (p.endsWith('/mi-panel/conteos/contar/73')) return respuestaJson(contarJson());
        return respuestaJson({'success': true});
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
      await tester.pumpAndSettle();

      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_de_otros')), 200, scrollable: lista);
      expect(find.text('Conteo #70'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Conteo #70')).dy, lessThan(tester.getTopLeft(find.byKey(const ValueKey('cn_de_otros'))).dy),
          reason: 'los propios van primero');
      expect(find.textContaining('De otros'), findsOneWidget);
      expect(find.textContaining('2', findRichText: true), findsWidgets);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_otro_73')), 200, scrollable: lista);
      expect(find.text('Conteo #71'), findsOneWidget, reason: 'el que ya sale en la lista no se repite');
      expect(find.textContaining('Cuentan Zoar Rollings, Pedro Pérez'), findsOneWidget);
      expect(find.text('De María López · 12 de 20 listos · guardado hace 5 min'), findsOneWidget);
      expect(find.text('También ayuda Luis Gómez'), findsOneWidget);
      expect(find.byKey(const ValueKey('cn_seguir_ayudando')), findsOneWidget, reason: 'en el de otro, ayudar en vez de su paso');
      expect(find.text('✏️ Continuar el conteo'), findsOneWidget, reason: 'solo en el propio');

      final ayudar = find.descendant(of: find.byKey(const ValueKey('cn_otro_73')), matching: find.text('Ayudar a contar'));
      await tester.ensureVisible(ayudar);
      await tester.pumpAndSettle();
      await tester.tap(ayudar);
      await tester.pumpAndSettle();
      final abrir = pedidas.lastWhere((r) => r.url.path.contains('/mi-panel/conteos/contar/'));
      expect(abrir.url.path, endsWith('/contar/73'));
      expect(abrir.url.queryParameters['ayudar'], '1');
      expect(find.text('Estás ayudando a Zoar Rollings a contar'), findsOneWidget);
      expect(find.text('Lo cuentan 2 personas'), findsOneWidget);
      expect(find.text('Zoar Rollings (su conteo): 40 productos · Pedro Pérez: 3 productos'), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_terminar')), findsNothing, reason: 'terminar le toca al dueño');
      expect(find.byKey(const ValueKey('cc_buscar')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('con una búsqueda, lo ofrecido para ayudar no sale', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteos/inicio') || p.endsWith('/mi-panel/conteos/datos')) return respuestaJson(panelJson());
        return respuestaJson({'success': true});
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'GHMOIL');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Conteo #71'), 200, scrollable: lista);
      expect(find.byKey(const ValueKey('cn_otro_73')), findsNothing);
      expect(find.byKey(const ValueKey('cn_de_otros')), findsOneWidget, reason: 'el de otro que ya sale en la lista sí');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('la herramienta del chat: «De otros» con «Ayudar a contar» y «Seguir ayudando»', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteo-inventario')) {
          return respuestaJson({
            'success': true,
            'puede': true,
            'yo': 3,
            'bloqueo': null,
            'abiertos': [],
            'de_otros': [deOtro(73), deOtro(74, ayudo: true)],
            'rechazados': [],
            'enviados': [],
            'grupos': [],
          });
        }
        if (p.contains('/mi-panel/conteos/contar/')) return respuestaJson(contarJson());
        return respuestaJson({'success': true});
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cn_otro_74')), 200, scrollable: lista);
      expect(find.byKey(const ValueKey('ci_de_otros')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cn_otro_74')), matching: find.text('Seguir ayudando')), findsOneWidget);
      final seguir = find.descendant(of: find.byKey(const ValueKey('cn_otro_74')), matching: find.text('Seguir ayudando'));
      await tester.ensureVisible(seguir);
      await tester.pumpAndSettle();
      await tester.tap(seguir);
      await tester.pumpAndSettle();
      final abrir = pedidas.lastWhere((r) => r.url.path.contains('/mi-panel/conteos/contar/'));
      expect(abrir.url.path, endsWith('/contar/74'));
      expect(abrir.url.queryParameters.containsKey('ayudar'), isFalse, reason: 'quien ya ayuda lo abre sin la marca');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
