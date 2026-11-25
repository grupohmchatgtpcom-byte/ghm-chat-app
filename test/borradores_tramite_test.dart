import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/tramite_nuevo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// `ajax/form_data` de [clave], como lo arma el servidor (con las listas largas: proveedores, productos, gastos fijos).
Map<String, dynamic> _formData(String clave) => {
      'ok': true,
      'clave': clave,
      'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
      'fecha_hoy_iso': '2026-10-29',
      'fecha_hoy_fmt': '29/10/2026',
      'tasa_bcv': 36.5,
      'tiene_tasa_hoy': true,
      'categorias': [
        {'id': 3, 'nombre': 'Aportes', 'color': '#000'},
      ],
      'gastos_fijos': [],
      'cuentas_propias': [
        {'id': 2, 'nombre': 'Banesco 0134'},
      ],
      'bancos_nacionales': [],
      'productos': [],
      'proveedores': [
        {
          'proveedor_id': 45,
          'proveedor_nombre': 'Repuestos Oriente C.A.',
          'proveedor_telefono': '04141234567',
          'proveedor_documento': 'J-12345678-9',
          'proveedor_direccion': 'Maturín',
          'pm_banco': 'Banesco',
          'pm_cedula': 'V-1234567',
          'pm_telefono': '04141234567',
        },
      ],
    };

/// El servidor de mentira de los trámites: sus listas y guardar. Con [sinRed], todo falla como sin señal.
class _Servidor {
  _Servidor(this.clave);

  final String clave;
  bool sinRed = false;
  final pedidas = <http.Request>[];
  late final api = Api(cliente: MockClient((r) async {
    pedidas.add(r);
    if (sinRed) throw const SocketException('Sin red');
    if (r.url.path.endsWith('/ajax/form_data')) return respuestaJson(_formData(clave));
    if (r.url.path.endsWith('/gastos/registrar-ingreso')) return respuestaJson({'ok': true, 'id': 88, 'ficha_en': 'el grupo «Caja»'});
    return respuestaJson({'ok': true, 'mensaje_id': 9, 'mensaje': 'Solicitud de pago registrada exitosamente y publicada en el chat.'});
  }));

  /// Lo último que se mandó a guardar.
  http.Request? get envio => pedidas.where((r) => r.method == 'POST').lastOrNull;
}

/// La sesión de la app: el usuario 3, con su almacén.
AppEstado _sesion(Api api, AlmacenLocal local) => AppEstado(api: api, almacen: AlmacenFalso(), local: local)
  ..arranque = Arranque.fromJson({
    'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
    'permisos': {},
    'herramientas_propias': [],
  });

/// La app con su sesión y un botón «abrir» que abre el trámite, como el ⊞ del chat; [alVolver] recibe lo que devolvió.
Future<void> _montar(WidgetTester tester, AppEstado sesion, Future<String?> Function(BuildContext c) abrir, {void Function(String?)? alVolver}) {
  return tester.pumpWidget(ChangeNotifierProvider.value(
    value: sesion,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final r = await abrir(context);
                alVolver?.call(r);
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  ));
}

Future<void> _abrir(WidgetTester tester) async {
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

/// Lo guardado con esa clave, o null si no hay nada (o se borró).
Map<String, dynamic>? _guardado(AlmacenEnMemoria local, String clave) {
  final t = local.datos[clave];
  return t == null || t.isEmpty ? null : jsonDecode(t) as Map<String, dynamic>;
}

/// El valor de un campo de un `multipart/form-data` (con o sin las cabeceras de texto UTF-8 que pone `http`).
String? _campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

String _cuerpo(http.Request r) => utf8.decode(r.bodyBytes, allowMalformed: true);

/// Escribe en el campo [f], bajando la lista hasta él (los de abajo no se construyen hasta verse).
Future<void> _escribirEn(WidgetTester tester, Finder f, String texto) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.enterText(f, texto);
  await tester.pump();
}

Future<void> _escribir(WidgetTester tester, String etiqueta, String texto) => _escribirEn(tester, find.widgetWithText(TextField, etiqueta), texto);

/// Lo escrito en el campo de esa etiqueta (bajando hasta él).
Future<String> _texto(WidgetTester tester, String etiqueta) async {
  final f = find.widgetWithText(TextField, etiqueta);
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  return tester.widget<TextField>(f).controller!.text;
}

/// Toca algo que puede quedar tapado por el pie fijo.
Future<void> _tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Copiar, leer o borrar archivos es disco de verdad, que no avanza con el reloj de mentira de las pruebas: se le deja
/// correr hasta que se cumpla [listo].
Future<void> _esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 100 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

/// Una foto PNG de 1×1, de verdad (la pantalla la pinta).
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

/// El borrador de los trámites del chat (29 oct 2026): lo escrito, los ítems y los soportes (copiados fuera de la caché)
/// se guardan en el teléfono y, al volver a abrir, se ofrece seguir con ellos.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('borradores_tramite_');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    Borrador.carpetaDePrueba = null;
    TramiteNuevoPantalla.elegirDePrueba = null;
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // Un borrado de fondo de la pantalla aún en curso: es la carpeta temporal del sistema.
    }
  });

  /// La carpeta de las copias del borrador de [clave], ya creada.
  Directory carpetaDe(String clave) => Directory('${Borrador.carpetaDePrueba!.path}/$clave')..createSync(recursive: true);

  test('la clave: una por persona, por trámite y por la conversación', () {
    expect(TramiteNuevoPantalla.claveBorrador(3, 'solicitud_pago', 77), 'u3_borrador_solicitud_pago_c77');
    expect(TramiteNuevoPantalla.claveBorrador(3, 'ingreso', 0), 'u3_borrador_ingreso_c0');
  });

  testWidgets('la solicitud de pago: rellenar, salir y volver a abrir; «Seguir» la restaura y enviarla la borra', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('solicitud_pago');
    const clave = 'u3_borrador_solicitud_pago_c77';
    String? devuelto;
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'solicitud_pago', conv: 77), alVolver: (r) => devuelto = r);
    await _abrir(tester);
    expect(find.textContaining('a medias'), findsNothing, reason: 'no había nada');

    await _escribir(tester, 'Nombre o razón social *', 'repuestos oriente c.a.');
    await tester.pumpAndSettle();
    expect(find.text('✓ Proveedor registrado: se completan sus datos.'), findsOneWidget);
    await _escribir(tester, 'Descripción *', 'Filtro de aceite');
    await _escribir(tester, 'Cantidad', '2');
    await _escribir(tester, 'Precio unitario (\$)', '12,50');
    await _tocar(tester, find.text('Agregar ítem'));
    await tester.scrollUntilVisible(find.text('Ítem 2'), 200, scrollable: find.byType(Scrollable).first);
    final item2 = find.ancestor(of: find.text('Ítem 2'), matching: find.byType(Container)).first;
    await _escribirEn(tester, find.descendant(of: item2, matching: find.widgetWithText(TextField, 'Descripción *')), 'Correa de tiempo');
    await _escribirEn(tester, find.descendant(of: item2, matching: find.widgetWithText(TextField, 'Precio unitario (\$)')), '8');
    await _escribir(tester, 'Algo que deba saber quien lo aprueba', 'Urgente');

    await tester.pageBack();
    await tester.pumpAndSettle();
    final g = _guardado(local, clave)!;
    expect(g['prov_id'], 45);
    expect([for (final i in g['items'] as List) (i as Map)['descripcion']], ['Filtro de aceite', 'Correa de tiempo']);
    expect((g['datos'] as Map).containsKey('proveedores'), isFalse, reason: 'sin las listas largas');

    await _abrir(tester);
    expect(find.text('Tienes una solicitud de pago a medias'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(await _texto(tester, 'Nombre o razón social *'), 'repuestos oriente c.a.');
    expect(find.text('✓ Proveedor registrado: se completan sus datos.'), findsOneWidget);
    expect(await _texto(tester, 'Teléfono *'), '04141234567');

    await _tocar(tester, find.text('Enviar solicitud de pago'));
    expect(devuelto, 'Solicitud de pago registrada exitosamente y publicada en el chat.');
    final cuerpo = _cuerpo(s.envio!);
    expect(_campo(cuerpo, 'payload[proveedor_id]'), '45');
    expect(_campo(cuerpo, 'payload[proveedor_telefono]'), '04141234567');
    expect(_campo(cuerpo, 'payload[metodo_bancario]'), 'pago_movil');
    expect(_campo(cuerpo, 'payload[pm_banco]'), 'Banesco');
    expect(_campo(cuerpo, 'payload[items][0][descripcion]'), 'Filtro de aceite');
    expect(_campo(cuerpo, 'payload[items][0][cantidad]'), '2');
    expect(_campo(cuerpo, 'payload[items][0][precio_unitario]'), '12.5');
    expect(_campo(cuerpo, 'payload[items][1][descripcion]'), 'Correa de tiempo');
    expect(_campo(cuerpo, 'payload[items][1][precio_unitario]'), '8');
    expect(_campo(cuerpo, 'payload[observaciones]'), 'Urgente');
    expect(local.datos[clave], '', reason: 'enviada: el borrador sobra');

    await _abrir(tester);
    expect(find.textContaining('a medias'), findsNothing, reason: 'ya no se ofrece');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la foto de un ítem vuelve de su copia y sale con la solicitud; enviada, la copia se borra', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('solicitud_pago');
    const clave = 'u3_borrador_solicitud_pago_c77';
    final foto = File('${carpetaDe(clave).path}/1_foto.png')..writeAsBytesSync(_png);
    await Borrador(local, clave: clave).guardar({
      'prov_nombre': 'Ferretería El Tornillo',
      'prov_tel': '04145550000',
      'items': [
        {'tipo': 'servicio', 'descripcion': 'Reparar la santamaría', 'marca': '', 'cantidad': '1', 'precio': '40', 'foto': foto.path},
      ],
    });
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'solicitud_pago', conv: 77));
    await _abrir(tester);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byType(Image), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byType(Image), findsOneWidget, reason: 'la foto, de su copia');

    await _tocar(tester, find.text('Enviar solicitud de pago'));
    final cuerpo = _cuerpo(s.envio!);
    expect(_campo(cuerpo, 'payload[proveedor_nombre]'), 'Ferretería El Tornillo');
    expect(_campo(cuerpo, 'payload[items][0][tipo]'), 'servicio');
    expect(_campo(cuerpo, 'payload[items][0][descripcion]'), 'Reparar la santamaría');
    expect(_campo(cuerpo, 'payload[items][0][foto_base64]'), 'data:image/jpeg;base64,${base64Encode(_png)}');
    expect(local.datos[clave], '');
    await _esperarDisco(tester, () => !foto.existsSync());
    expect(foto.existsSync(), isFalse, reason: 'enviada: su copia, fuera');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el ingreso: los soportes se copian, vuelven con «Seguir» aunque se vacíe la caché, y se suben las copias', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('ingreso');
    const clave = 'u3_borrador_ingreso_c77';
    final cache = Directory('${tmp.path}/cache')..createSync();
    final uno = File('${cache.path}/recibo.pdf')..writeAsStringSync('%PDF-uno');
    final dos = File('${cache.path}/transferencia.pdf')..writeAsStringSync('%PDF-dos');
    TramiteNuevoPantalla.elegirDePrueba = (origen) async => [uno.path, dos.path];
    String? devuelto;
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'ingreso', conv: 77), alVolver: (r) => devuelto = r);
    await _abrir(tester);
    await _escribir(tester, 'Descripción del ingreso *', 'Aporte del socio');
    await _escribir(tester, 'Monto en \$', '10');
    await tester.scrollUntilVisible(find.text('PDF o foto'), 200, scrollable: find.byType(Scrollable).first);
    await _tocar(tester, find.text('PDF o foto'));
    await _esperarDisco(tester, () => find.text('2 de 4 soportes.').evaluate().isNotEmpty);
    expect(find.text('2 de 4 soportes.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    final g = _guardado(local, clave)!;
    final copias = [for (final x in g['soportes'] as List) (x as Map)['ruta'] as String];
    expect(copias, hasLength(2));
    expect(copias, everyElement(startsWith(carpetaDe(clave).path)), reason: 'copias, fuera de la caché que Android vacía');
    // Android vacía la caché: los originales ya no están.
    uno.deleteSync();
    dos.deleteSync();

    await _abrir(tester);
    expect(find.text('Tienes un ingreso a medias'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(await _texto(tester, 'Descripción del ingreso *'), 'Aporte del socio');
    expect(await _texto(tester, 'Monto en \$'), '10');
    expect(await _texto(tester, 'Total Bs *'), '365,00');
    await tester.scrollUntilVisible(find.text('2 de 4 soportes.'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('2 de 4 soportes.'), findsOneWidget, reason: 'de sus copias');

    // Subir lee los archivos (disco de verdad): mientras, el botón gira.
    final guardar = find.widgetWithText(FilledButton, 'Guardar ingreso');
    await tester.ensureVisible(guardar);
    await tester.pumpAndSettle();
    await tester.tap(guardar);
    await tester.pump();
    await _esperarDisco(tester, () => devuelto != null);
    await tester.pumpAndSettle();
    expect(devuelto, 'Ingreso #88 registrado en el Flujo de Caja. Su ficha quedó en el grupo «Caja».');
    final envio = s.envio!;
    expect(envio.url.path, endsWith('/gastos/registrar-ingreso'));
    final cuerpo = _cuerpo(envio);
    expect(_campo(cuerpo, 'descripcion'), 'Aporte del socio');
    expect(cuerpo, isNot(contains('name="categoria_id"')), reason: 'el ingreso ya no lleva categoría (31 oct 2026)');
    expect(_campo(cuerpo, 'fecha'), '2026-10-29');
    expect(cuerpo, contains('filename="soporte-1.pdf"'));
    expect(cuerpo, contains('filename="soporte-2.pdf"'));
    expect(cuerpo, contains('%PDF-uno'));
    expect(cuerpo, contains('%PDF-dos'));
    expect(local.datos[clave], '', reason: 'guardado: el borrador sobra');
    await _esperarDisco(tester, () => copias.every((c) => !File(c).existsSync()));
    expect(copias.where((c) => File(c).existsSync()), isEmpty, reason: 'y sus copias');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el egreso: «Empezar otro» lo deja vacío y borra lo guardado con su comprobante', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('egreso');
    const clave = 'u3_borrador_egreso_c77';
    final copia = File('${carpetaDe(clave).path}/1_comprobante.pdf')..writeAsStringSync('%PDF');
    final copiaFac = File('${carpetaDe(clave).path}/2_factura.pdf')..writeAsStringSync('%PDF-fac');
    await Borrador(local, clave: clave).guardar({
      'desc': 'Pago de internet',
      'categoria': '3',
      'monto': '1.500,00',
      'soporte': {'ruta': copia.path, 'nombre': 'comprobante.pdf', 'tipo': 'application/pdf'},
      'factura': {'ruta': copiaFac.path, 'nombre': 'factura.pdf', 'tipo': 'application/pdf'},
    });
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'egreso', conv: 77));
    await _abrir(tester);
    expect(find.text('Tienes un egreso a medias'), findsOneWidget);
    await tester.tap(find.text('Empezar otro'));
    await tester.pumpAndSettle();
    expect(await _texto(tester, 'Descripción *'), isEmpty);
    expect(await _texto(tester, 'Monto en Bs *'), isEmpty);
    expect(find.text('comprobante.pdf'), findsNothing);
    expect(find.text('factura.pdf'), findsNothing);
    expect(local.datos[clave], '', reason: 'lo guardado, fuera');
    await _esperarDisco(tester, () => !copia.existsSync() && !copiaFac.existsSync());
    expect(copia.existsSync(), isFalse, reason: 'y la copia del comprobante');
    expect(copiaFac.existsSync(), isFalse, reason: 'y la copia de la factura');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el de otro grupo, el de otro trámite o el de otra persona no sale', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('solicitud_pago');
    for (final k in ['u3_borrador_solicitud_pago_c78', 'u3_borrador_presupuesto_c77', 'u9_borrador_solicitud_pago_c77']) {
      await Borrador(local, clave: k).guardar({'prov_nombre': 'Otro proveedor'});
    }
    final antes = Map<String, String>.of(local.datos);
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'solicitud_pago', conv: 77));
    await _abrir(tester);
    expect(find.textContaining('a medias'), findsNothing);
    expect(await _texto(tester, 'Nombre o razón social *'), isEmpty);
    expect(local.datos, antes, reason: 'los de los demás, intactos');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin red, el egreso guardado se abre igual, con las listas que se guardaron', (tester) async {
    final local = AlmacenEnMemoria();
    final s = _Servidor('egreso')..sinRed = true;
    const clave = 'u3_borrador_egreso_c77';
    final copia = File('${carpetaDe(clave).path}/1_comprobante.pdf')..writeAsStringSync('%PDF');
    final copiaFac = File('${carpetaDe(clave).path}/2_factura.pdf')..writeAsStringSync('%PDF-fac');
    final datos = Map<String, dynamic>.of(_formData('egreso'))
      ..remove('proveedores')
      ..remove('productos')
      ..remove('gastos_fijos')
      ..remove('bancos_nacionales');
    await Borrador(local, clave: clave).guardar({
      'datos': datos,
      'fecha': '2026-10-28',
      'desc': 'Pago de internet',
      'categoria': '3',
      'forma': 'zelle',
      'monto': '25',
      'soporte': {'ruta': copia.path, 'nombre': 'comprobante.pdf', 'tipo': 'application/pdf'},
      'factura': {'ruta': copiaFac.path, 'nombre': 'factura.pdf', 'tipo': 'application/pdf'},
    });
    await _montar(tester, _sesion(s.api, local), (c) => abrirTramiteNuevo(c, api: s.api, clave: 'egreso', conv: 77));
    await _abrir(tester);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión: se abrió lo que tenías guardado. Para enviarlo hace falta internet.'), findsOneWidget);
    expect(find.text('Tasa diaria operativa: 36,50 Bs/\$'), findsOneWidget, reason: 'de lo que se guardó del servidor');
    expect(await _texto(tester, 'Descripción *'), 'Pago de internet');
    expect(find.text('28/10/2026'), findsOneWidget, reason: 'la fecha que tenía');
    expect(tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>).first).value, '3', reason: 'su categoría, de la lista guardada');
    expect(await _texto(tester, 'Monto en \$ *'), '25');
    await tester.scrollUntilVisible(find.text('comprobante.pdf'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('comprobante.pdf'), findsOneWidget, reason: 'y su comprobante');
    await tester.scrollUntilVisible(find.text('factura.pdf'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('factura.pdf'), findsOneWidget, reason: 'y su factura');
    await tester.pumpWidget(const SizedBox());
  });
}
