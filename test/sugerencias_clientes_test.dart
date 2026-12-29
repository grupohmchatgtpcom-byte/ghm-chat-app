import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/revision_panel.dart';
import 'package:chat_ghm/ui/ficha_sugerencia.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Las sugerencias de los clientes de «Revisión gratis» en la app (0.9.36, 11 nov 2026): la ficha `revision_sugerencia` del chat
// (`renderizarTarjetaSugerencia` de la web) y la pestaña «Sugerencias» del panel (`vistaSugerencias`). Contra el servidor que
// está en producción desde el 10 nov (`RevisionGratis\Buzon` y `AvisoSugerencia`).

const _saludo = 'Hola María, te escribimos de GHMOIL: gracias por tu sugerencia.';

final _largo = List.filled(
  3,
  'Llevo tres años haciendo el cambio de aceite con ustedes y siempre me atienden muy bien; lo que sí me gustaría es poder '
  'apartar la hora por WhatsApp, porque el sábado esperé casi una hora.',
).join('\n\n');

Map<String, dynamic> _snapshot({
  String texto = 'Sería bueno que abrieran los domingos en la mañana.',
  String? telefono = '0414-1234567',
  String? whatsapp = '584141234567',
  List<String> carros = const ['Toyota Corolla 2015'],
  bool leida = false,
}) =>
    {
      'titulo': 'Sugerencia de un cliente',
      'sugerencia_id': 41,
      'texto': texto,
      'cliente': 'María José Pérez',
      'cedula': '12.345.678',
      'telefono': telefono,
      'whatsapp': whatsapp,
      'carros': carros,
      'tienda': 'GHMOIL',
      'fecha': '11/11/2026',
      'hora': '3:45 pm',
      'leida': leida,
      'leida_txt': leida ? 'Leída por Marcos el 11 nov 2026' : null,
      'link': '/chat/mi-panel/revision-gratis?tab=sugerencias',
    };

FichaAccion _ficha(Map<String, dynamic> s, {int id = 41}) => FichaAccion(clave: 'buzon_ghmoil', entidadTipo: 'revision_sugerencia', entidadId: id, snapshot: s);

/// La ficha sola, a [ancho] puntos (con la letra de las pruebas, cada letra mide lo que su tamaño).
Future<void> _pintarFicha(WidgetTester tester, FichaAccion f, {double ancho = 440, Api? api}) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(alignment: Alignment.topLeft, child: SizedBox(width: ancho, child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api ?? Api())))),
      ),
    ),
  ));
  await tester.pump();
}

/// Lo que se abre con `launchUrl` (el canal de `url_launcher` en las pruebas).
List<String> _escucharEnlaces() {
  const canal = MethodChannel('plugins.flutter.io/url_launcher');
  final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final abiertos = <String>[];
  mensajero.setMockMethodCallHandler(canal, (c) async {
    if (c.method == 'launch') abiertos.add('${(c.arguments as Map)['url']}');
    return true;
  });
  addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
  return abiertos;
}

Map<String, dynamic> _fila(int id, {bool leida = false, String tienda = 'GHMOIL'}) => {
      'id': id,
      'texto': 'Sugerencia $id: abran los domingos.',
      'fecha': '11 nov 2026',
      'hora': '3:45 pm',
      'tienda': tienda,
      'cliente': 'Cliente $id',
      'cliente_id': id + 100,
      'cedula': '12.345.678',
      'telefono': '0414-1234567',
      'whatsapp': '584141234567',
      'carros': ['Toyota Corolla 2015'],
      'leida': leida,
      'leida_txt': leida ? 'Leída por Ana el 10 nov 2026' : null,
    };

/// El buzón del servidor: ordena como `Buzon::lista` (las sin leer primero, luego las más nuevas), pagina por `desde` y marca.
class _Buzon {
  _Buzon(List<int> ids, {this.porPagina = 25, Set<int>? leidas, this.ver = true, this.gestionar = false, this.tiendas = 1, this.nuevasDeTodas})
      : _ids = List.of(ids),
        _leidas = leidas ?? <int>{};

  final List<int> _ids;
  final Set<int> _leidas;
  final int porPagina;
  final bool ver;
  final bool gestionar;
  final int tiendas;

  /// Lo que contesta `nuevas` al marcar: el servidor lo da de TODAS las tiendas de quien mira. Null: las de aquí.
  final int? nuevasDeTodas;

  /// `inicio` contesta así (403: quien mira no ve el panel).
  int estadoInicio = 200;

  /// La lista falla así: 500, o sin red.
  int? estadoLista;
  bool sinRed = false;

  int sugerenciasNuevasDelResumen = 0;

  /// Lo que escribió el cliente, si no es el de siempre.
  final textos = <int, String>{};
  final pedidos = <http.Request>[];

  List<http.Request> get listas => [for (final r in pedidos) if (r.method == 'GET' && r.url.path.endsWith('/sugerencias')) r];
  List<http.Request> get marcadas => [for (final r in pedidos) if (r.method == 'POST' && r.url.path.endsWith('/leida')) r];

  int get _nuevas => _ids.where((i) => !_leidas.contains(i)).length;

  List<int> get _orden => List.of(_ids)
    ..sort((a, b) {
      final la = _leidas.contains(a), lb = _leidas.contains(b);
      return la == lb ? b.compareTo(a) : (la ? 1 : -1);
    });

  Api api() => Api(cliente: MockClient((r) async {
        pedidos.add(r);
        final ruta = r.url.path;
        if (ruta.endsWith('/inicio')) {
          if (estadoInicio != 200) return respuestaJson({'message': 'No tienes permiso para ver Revisión gratis.'}, estadoInicio);
          return respuestaJson({
            'ok': true,
            'ver': ver,
            'gestionar': gestionar,
            'hacer': false,
            'plantilla': false,
            'ubicaciones': [
              {'id': 19, 'nombre': 'GHMOIL'},
              if (tiendas > 1) {'id': 4, 'nombre': 'TIENDA EL MAYOR'},
            ],
          });
        }
        if (r.method == 'POST' && ruta.endsWith('/leida')) {
          final id = int.parse(r.url.pathSegments[r.url.pathSegments.length - 2]);
          _leidas.add(id);
          return respuestaJson({'ok': true, 'fila': _fila(id, leida: true), 'nuevas': nuevasDeTodas ?? _nuevas});
        }
        if (ruta.endsWith('/sugerencias')) {
          if (sinRed) throw http.ClientException('sin red');
          if (estadoLista != null) return respuestaJson({'message': 'El servidor se cayó.'}, estadoLista!);
          final desde = int.tryParse(r.url.queryParameters['desde'] ?? '') ?? 0;
          final orden = _orden;
          final pagina = orden.skip(desde).take(porPagina).toList();
          return respuestaJson({
            'ok': true,
            'total': orden.length,
            'nuevas': _nuevas,
            'mas': orden.length > desde + pagina.length,
            'filas': [
              for (final id in pagina) {..._fila(id, leida: _leidas.contains(id)), if (textos[id] != null) 'texto': textos[id]},
            ],
          });
        }
        if (ruta.endsWith('/datos')) {
          return respuestaJson({'ok': true, 'visitas': 1, 'cambios': 0, 'carros_nuevos': 0, 'por_contactar': 0, 'sugerencias_nuevas': sugerenciasNuevasDelResumen, 'entradas': 0, 'escaneos': 0, 'puntos': [], 'tiendas': [], 'aceites': []});
        }
        if (ruta.endsWith('/tiendas')) return respuestaJson({'ok': true, 'tiendas': []});
        return respuestaJson({'ok': true, 'total': 0, 'mas': false, 'filas': []});
      }));
}

Future<void> _abrirPanel(WidgetTester tester, Api api, {String pestana = pestanaSugerencias}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: RevisionPanelPantalla(api: api, pestana: pestana)));
  await tester.pumpAndSettle();
}

/// El número de la pestaña flotante «Buzón» (suma sugerencias sin leer + pedidos pendientes).
Finder _numero(String n) => find.descendant(of: find.byKey(const ValueKey('rp_tab_buzon')), matching: find.text(n));

void main() {
  group('la ficha', () {
    test('es su tipo, su hilo es el de la sugerencia y se llama «Sugerencia · cliente»', () {
      final f = _ficha(_snapshot());
      expect(tipoDeFicha(f), TipoFicha.sugerencia, reason: 'antes caía en «trámite»');
      expect(comentariosDe(f), (tipo: 'revision_sugerencia', id: 41, titulo: 'Sugerencia · María José Pérez'));
      expect(comentariosDe(_ficha({..._snapshot(), 'sugerencia_id': 77}, id: 0))?.id, 77, reason: 'sin entidad, el del snapshot');
      expect(comentariosDe(_ficha({..._snapshot(), 'cliente': ''}))?.titulo, 'Sugerencia de un cliente');
      expect(f.titulo, 'Sugerencia de un cliente', reason: 'lo que se cita o se copia del mensaje');
    });

    test('el saludo de WhatsApp, la llamada y los datos, como la web', () {
      final s = _snapshot();
      expect(saludoDeSugerencia(s), _saludo);
      final wa = Uri.parse(whatsappDeSugerencia(s));
      expect(wa.host, 'wa.me');
      expect(wa.path, '/584141234567');
      expect(wa.queryParameters['text'], _saludo);
      expect(llamadaDeSugerencia(s), 'tel:04141234567', reason: 'solo sus cifras, como la web');
      expect(whatsappDeSugerencia(_snapshot(whatsapp: null)), '');
      expect(llamadaDeSugerencia(_snapshot(telefono: null)), '');
      expect(saludoDeSugerencia({'cliente': '', 'tienda': ''}), 'Hola, te escribimos de la tienda: gracias por tu sugerencia.');
      // Los espacios de cada pieza no parten: la línea se corta entre un carro y otro, nunca entre el carro y su año.
      expect(datosDeSugerencia(_snapshot(carros: ['Ford Fiesta 2010', 'Chevrolet Aveo 2008'])), 'C.I.\u00A012.345.678 · Ford\u00A0Fiesta\u00A02010, Chevrolet\u00A0Aveo\u00A02008');
      expect(datosDeSugerencia({'cedula': null, 'carros': <String>[]}), '');
    });

    testWidgets('pinta la tienda, el cliente, sus datos, el texto y la fecha; la «leída» del snapshot no', (tester) async {
      await _pintarFicha(tester, _ficha(_snapshot(leida: true)));
      expect(find.byKey(const ValueKey('ficha_sugerencia')), findsOneWidget);
      expect(find.text('Sugerencia de un cliente'), findsOneWidget);
      expect(find.text('GHMOIL'), findsOneWidget, reason: 'la tienda, en su sello');
      expect(find.text('María José Pérez'), findsOneWidget);
      expect(find.text('C.I.\u00A012.345.678 · Toyota\u00A0Corolla\u00A02015'), findsOneWidget);
      expect(find.text('«Sería bueno que abrieran los domingos en la mañana.»'), findsOneWidget, reason: 'entre comillas y seleccionable');
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.text('11/11/2026, 3:45 pm'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_ver_sugerencias')), findsOneWidget);
      expect(find.textContaining('Leída'), findsNothing, reason: 'el estado de cuando salió es viejo: el de hoy está en el panel');
      expect(tester.takeException(), isNull);
    });

    testWidgets('WhatsApp abre wa.me con el saludo; Llamar, el teléfono', (tester) async {
      final abiertos = _escucharEnlaces();
      await _pintarFicha(tester, _ficha(_snapshot()));
      expect(find.text('Llamar'), findsOneWidget, reason: 'a lo ancho caben los dos nombres');

      await tester.tap(find.byKey(const ValueKey('ficha_sugerencia_whatsapp')));
      await tester.pump();
      expect(Uri.parse(abiertos.single).queryParameters['text'], _saludo);
      expect(abiertos.single, startsWith('https://wa.me/584141234567?text='));

      await tester.tap(find.byKey(const ValueKey('ficha_sugerencia_llamar')));
      await tester.pump();
      expect(abiertos.last, 'tel:04141234567');
      expect(find.text('No se pudo abrir el enlace.'), findsNothing);
    });

    testWidgets('sin teléfono no hay botones para responderle', (tester) async {
      await _pintarFicha(tester, _ficha(_snapshot(telefono: null, whatsapp: null)));
      expect(find.byKey(const ValueKey('ficha_sugerencia_whatsapp')), findsNothing);
      expect(find.byKey(const ValueKey('ficha_sugerencia_llamar')), findsNothing);
      expect(find.byKey(const ValueKey('ficha_ver_sugerencias')), findsOneWidget, reason: 'el panel, sí');

      // Con teléfono pero sin WhatsApp (un número que wa.me no entiende), solo «Llamar».
      await _pintarFicha(tester, _ficha(_snapshot(whatsapp: null)));
      expect(find.byKey(const ValueKey('ficha_sugerencia_whatsapp')), findsNothing);
      expect(find.byKey(const ValueKey('ficha_sugerencia_llamar')), findsOneWidget);
    });

    testWidgets('en la burbuja angosta «Llamar» se queda en su icono, con su etiqueta', (tester) async {
      await _pintarFicha(tester, _ficha(_snapshot()), ancho: 250);
      expect(find.byKey(const ValueKey('ficha_sugerencia_llamar')), findsOneWidget);
      expect(find.text('Llamar'), findsNothing, reason: 'cortado no se lee');
      expect(find.bySemanticsLabel('Llamar a María José Pérez'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('ficha_sugerencia_llamar'))).height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Ver todo» despliega el texto largo, y el corto no lo lleva', (tester) async {
      await _pintarFicha(tester, _ficha(_snapshot()));
      expect(find.byKey(const ValueKey('ficha_sugerencia_ver_todo')), findsNothing);

      await _pintarFicha(tester, _ficha(_snapshot(texto: _largo)));
      expect(find.byWidgetPredicate((w) => w is Text && w.maxLines == 9), findsOneWidget, reason: 'cortado en 9 líneas');
      expect(find.byType(SelectableText), findsNothing);
      expect(find.text('Ver todo'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('ficha_sugerencia_ver_todo'))).height, greaterThanOrEqualTo(44));

      await tester.tap(find.byKey(const ValueKey('ficha_sugerencia_ver_todo')));
      await tester.pumpAndSettle();
      expect(find.text('«$_largo»'), findsOneWidget, reason: 'entero, con sus saltos de línea');
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.text('Ver menos'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ficha_sugerencia_ver_todo')));
      await tester.pumpAndSettle();
      expect(find.text('Ver todo'), findsOneWidget);
    });

    testWidgets('«Ver en el panel» abre la pestaña Sugerencias', (tester) async {
      final b = _Buzon([41, 40], leidas: {40});
      await _pintarFicha(tester, _ficha(_snapshot()), api: b.api());
      await tester.tap(find.byKey(const ValueKey('ficha_ver_sugerencias')));
      await tester.pumpAndSettle();

      expect(find.byType(RevisionPanelPantalla), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tab_buzon')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_buzon_sugerencias')), findsOneWidget);
      expect(b.listas, hasLength(1));
    });

    testWidgets('a quien no ve el panel (403) se lo dice, sin romperse', (tester) async {
      final b = _Buzon([41])..estadoInicio = 403;
      await _pintarFicha(tester, _ficha(_snapshot()), api: b.api());
      await tester.tap(find.byKey(const ValueKey('ficha_ver_sugerencias')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rp_sin_acceso')), findsOneWidget);
      expect(find.text('No tienes acceso al panel'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing, reason: 'reintentar no le da el permiso');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a quien solo gestiona las tiendas le dice que las sugerencias no son suyas', (tester) async {
      final b = _Buzon([41], ver: false, gestionar: true);
      await _abrirPanel(tester, b.api());
      expect(find.text('No tienes acceso a las sugerencias de los clientes.'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tab_buzon')), findsNothing);
      expect(b.listas, isEmpty);
    });
  });

  group('la pestaña Sugerencias', () {
    testWidgets('las lista: «Nueva» en las sin leer, la leída apagada con quién la leyó, y el número en la pestaña', (tester) async {
      final b = _Buzon([41, 40, 39], leidas: {39});
      await _abrirPanel(tester, b.api());

      expect(find.byKey(const ValueKey('rp_sug_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_nueva_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_nueva_39')), findsNothing);
      expect(find.text('Leída por Ana el 10 nov 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_leida_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_leida_39')), findsNothing, reason: 'la leída no se vuelve a marcar');
      expect(find.text('GHMOIL · 11 nov 2026, 3:45 pm'), findsNWidgets(3));
      expect(find.text('«Sugerencia 41: abran los domingos.»'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_41_whatsapp')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_41_llamar')), findsOneWidget);
      expect(_numero('2'), findsOneWidget, reason: 'las sin leer');
      expect(find.byKey(const ValueKey('rp_sug_mas')), findsNothing);
      expect(b.listas.single.url.queryParameters['desde'], '0');
    });

    testWidgets('el texto largo se corta en 5 líneas con «Ver todo»', (tester) async {
      final b = _Buzon([41, 40]);
      b.textos[41] = _largo;
      await _abrirPanel(tester, b.api());
      expect(find.byWidgetPredicate((w) => w is Text && w.maxLines == 5), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_41_ver_todo')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_40_ver_todo')), findsNothing, reason: 'el corto, entero');

      await tester.tap(find.byKey(const ValueKey('rp_sug_41_ver_todo')));
      await tester.pumpAndSettle();
      expect(find.text('«$_largo»'), findsOneWidget);
    });

    testWidgets('«Marcar como leída» cambia esa fila y el número, sin pedir la lista otra vez', (tester) async {
      final b = _Buzon([41, 40, 39]);
      await _abrirPanel(tester, b.api());
      expect(_numero('3'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rp_sug_leida_40')));
      await tester.pumpAndSettle();

      expect(b.marcadas.single.url.path, endsWith('/mi-panel/revision-gratis/sugerencias/40/leida'));
      expect(find.byKey(const ValueKey('rp_sug_nueva_40')), findsNothing);
      expect(find.byKey(const ValueKey('rp_sug_leida_40')), findsNothing);
      expect(find.text('Leída por Ana el 10 nov 2026'), findsOneWidget, reason: 'la fila que devolvió el servidor');
      expect(find.byKey(const ValueKey('rp_sug_nueva_41')), findsOneWidget, reason: 'las demás, como estaban');
      expect(_numero('2'), findsOneWidget, reason: 'el `nuevas` del servidor');
      expect(b.listas, hasLength(1), reason: 'sin volver a pedir la lista');
    });

    testWidgets('«Ver más» pide desde las que hay; tras marcar una, desde una menos, y no repite', (tester) async {
      final b = _Buzon([50, 49, 48, 47, 46], porPagina: 2);
      await _abrirPanel(tester, b.api());
      expect(find.byKey(const ValueKey('rp_sug_50')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_48')), findsNothing);

      // Marcada, la 50 se va con las leídas en el servidor: pedir desde 2 se saltaría la 48.
      await tester.tap(find.byKey(const ValueKey('rp_sug_leida_50')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_sug_mas')));
      await tester.pumpAndSettle();
      expect(b.listas.last.url.queryParameters['desde'], '1');
      expect(find.byKey(const ValueKey('rp_sug_48')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_47')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rp_sug_mas')));
      await tester.pumpAndSettle();
      expect(b.listas.last.url.queryParameters['desde'], '3');
      expect(find.byKey(const ValueKey('rp_sug_46')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_50')), findsOneWidget, reason: 'la que volvió en la página no se repite');
      expect(find.byKey(const ValueKey('rp_sug_mas')), findsNothing, reason: 'ya no hay más');
    });

    testWidgets('sin ninguna, explica de dónde salen', (tester) async {
      await _abrirPanel(tester, _Buzon([]).api());
      expect(find.text('Todavía no hay sugerencias'), findsOneWidget);
      expect(find.text('Aquí salen las que escriban los clientes en el buzón de su ficha, en el portal de la tienda.'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_sug_nuevas')), findsNothing, reason: 'sin nuevas no hay número');
    });

    testWidgets('si la lista falla, lo dice, y «Reintentar» la trae', (tester) async {
      final b = _Buzon([41])..estadoLista = 500;
      await _abrirPanel(tester, b.api());
      expect(find.text('No se pudieron cargar las sugerencias'), findsOneWidget);
      expect(find.text('El servidor se cayó.'), findsOneWidget);

      b.estadoLista = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rp_sug_41')), findsOneWidget);
    });

    testWidgets('sin señal, lo dice', (tester) async {
      final b = _Buzon([41])..sinRed = true;
      await _abrirPanel(tester, b.api());
      expect(find.text('Sin conexión'), findsOneWidget);
      expect(find.text('Las sugerencias no llegaron. Revisa la señal e inténtalo de nuevo.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('con una tienda elegida, el número baja de a uno (el `nuevas` de marcar es de todas)', (tester) async {
      final b = _Buzon([41, 40], tiendas: 2, nuevasDeTodas: 9);
      await _abrirPanel(tester, b.api());
      await tester.tap(find.byKey(const ValueKey('rp_tienda')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TIENDA EL MAYOR').last);
      await tester.pumpAndSettle();
      expect(b.listas.last.url.queryParameters['ubicacion'], '4');
      expect(_numero('2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rp_sug_leida_41')));
      await tester.pumpAndSettle();
      expect(_numero('1'), findsOneWidget, reason: 'no el 9 de todas las tiendas');
    });

    testWidgets('antes de abrirla, el número sale del resumen', (tester) async {
      final b = _Buzon([41, 40, 39])..sugerenciasNuevasDelResumen = 4;
      await _abrirPanel(tester, b.api(), pestana: '');
      expect(_numero('4'), findsOneWidget, reason: 'el `sugerencias_nuevas` del resumen');
      expect(b.listas, isEmpty);

      await tester.tap(find.byKey(const ValueKey('rp_tab_buzon')));
      await tester.pumpAndSettle();
      expect(_numero('3'), findsOneWidget, reason: 'en cuanto llega la lista, el suyo');
    });
  });
}
