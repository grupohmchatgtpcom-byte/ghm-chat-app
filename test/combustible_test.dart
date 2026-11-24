import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/carga_combustible.dart';
import 'package:chat_ghm/pantallas/descarga_combustible.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_combustible.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void _telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void _angosto360(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

String? _campoMultipart(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

bool _tieneArchivoMultipart(String cuerpo, String campo) => cuerpo.contains('name="$campo"; filename=');

Future<void> _esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 300 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

File _crearFotoPrueba(Directory dir, String nombre) => File('${dir.path}/$nombre.jpg')..writeAsBytesSync(List<int>.filled(64, 9));

Map<String, dynamic> _deposito({int id = 1, String nombre = 'Galpón Central', double gas = 450, double die = 320}) => {
      'id': id,
      'nombre': nombre,
      'saldo_gasolina': gas,
      'saldo_diesel': die,
      'saldos': {'gasolina': gas, 'diesel': die},
    };

Map<String, dynamic> _estadoCarga({
  int id = 11,
  String estado = 'solicitada',
  String estadoLabel = 'Por verificar (Operaciones)',
  String color = '#92400e',
  String fondo = '#fef3c7',
  double litros = 150,
  String tipoComb = 'gasolina',
  String? tipoCombLabel,
  String deposito = 'Galpón Central',
  String proveedor = 'Planta PDVSA',
  double? monto,
  String? moneda,
  double? saldoAntes,
  double? saldoDespues,
  List<Map<String, dynamic>>? fotos,
  List<Map<String, dynamic>>? pasos,
  List<Map<String, dynamic>>? acciones,
}) =>
    {
      'existe': true,
      'formato': 'carga_combustible',
      'id': id,
      'titulo': 'Solicitud de carga de combustible',
      'numero': 'Carga #$id',
      'evento': estado,
      'estado': estado,
      'estado_label': estadoLabel,
      'estado_color': color,
      'estado_fondo': fondo,
      'tipo_combustible': tipoComb,
      'tipo_combustible_label': tipoCombLabel ?? (tipoComb == 'diesel' ? 'Diésel' : 'Gasolina'),
      'litros': litros,
      'deposito': deposito,
      'origen_proveedor': proveedor,
      'monto_total': monto,
      'moneda': moneda ?? 'USD',
      'observacion': 'Guía #881',
      'fotos': fotos ?? const [],
      'saldo_antes': saldoAntes,
      'saldo_despues': saldoDespues,
      'solicitante': {'id': 7, 'nombre': 'Pedro Ríos'},
      'pasos': pasos ??
          const [
            {'clave': 'solicitada', 't': 'Solicitada', 'hecho': true, 'quien': 'Pedro Ríos', 'cuando': '2026-11-24 09:00:00', 'nota': 'Guía #881'},
            {'clave': 'operaciones', 't': 'Verifica Operaciones', 'hecho': false, 'quien': '', 'cuando': '', 'nota': ''},
            {'clave': 'direccion', 't': 'Aprueba Dirección', 'hecho': false, 'quien': '', 'cuando': '', 'nota': ''},
          ],
      'acciones': acciones ?? const [],
    };

Map<String, dynamic> _estadoDescarga({
  int id = 12,
  String estado = 'procesada',
  String estadoLabel = 'Aprobada y descargada',
  String color = '#15803d',
  String fondo = '#dcfce7',
  String origenTipo = 'deposito',
  String origenLabel = 'Galpón Central',
  String destinoTipo = 'vehiculo',
  String destinoLabel = 'NPR01 · Chevrolet NPR',
  double litros = 80,
  String tipoComb = 'diesel',
  double? montoGastado,
  String? moneda,
  double? saldoAntes,
  double? saldoDespues,
  List<Map<String, dynamic>>? fotos,
  List<Map<String, dynamic>>? pasos,
  List<Map<String, dynamic>>? acciones,
}) =>
    {
      'existe': true,
      'formato': 'descarga_combustible',
      'id': id,
      'titulo': 'Solicitud de descarga de combustible',
      'numero': 'Descarga #$id',
      'evento': estado,
      'estado': estado,
      'estado_label': estadoLabel,
      'estado_color': color,
      'estado_fondo': fondo,
      'origen_tipo': origenTipo,
      'origen_label': origenLabel,
      'toca_deposito': origenTipo == 'deposito',
      'tipo_combustible': tipoComb,
      'tipo_combustible_label': tipoComb == 'diesel' ? 'Diésel' : 'Gasolina',
      'litros': litros,
      'destino_tipo': destinoTipo,
      'destino_label': destinoLabel,
      'monto_gastado': montoGastado,
      'moneda': moneda ?? 'USD',
      'observacion': 'Ruta oriente',
      'fotos': fotos ?? const [],
      'saldo_antes': saldoAntes,
      'saldo_despues': saldoDespues,
      'solicitante': {'id': 7, 'nombre': 'Pedro Ríos'},
      'pasos': pasos ??
          const [
            {'clave': 'solicitada', 't': 'Solicitada', 'hecho': true, 'quien': 'Pedro Ríos', 'cuando': '2026-11-24 08:30:00', 'nota': 'Ruta oriente'},
            {'clave': 'operaciones', 't': 'Verificada por Operaciones', 'hecho': true, 'quien': 'Laura Gil', 'cuando': '2026-11-24 08:40:00', 'nota': 'Validado'},
            {'clave': 'direccion', 't': 'Aprobada y descontada del depósito', 'hecho': true, 'quien': 'Carlos Paz', 'cuando': '2026-11-24 08:50:00', 'nota': 'Autorizado'},
          ],
      'acciones': acciones ?? const [],
    };

void main() {
  setUp(() {
    EstadosCombustible.olvidar();
    camaraDePrueba = null;
    Apariencia.instancia.ponerModo('diurno');
  });

  tearDown(() {
    EstadosCombustible.olvidar();
    camaraDePrueba = null;
    Apariencia.instancia.ponerModo('diurno');
  });

  group('Registro e identificación de fichas de combustible', () {
    test('las herramientas nativas y del grupo incluyen carga y descarga de combustible', () {
      expect(herramientasNativas, containsAll(['carga_combustible', 'descarga_combustible']));
      expect(herramientasDeGrupo.any((h) => h.$1 == 'carga_combustible' && h.$2 == '⛽'), isTrue);
      expect(herramientasDeGrupo.any((h) => h.$1 == 'descarga_combustible' && h.$2 == '🛢️'), isTrue);
    });

    test('tipoDeFicha reconoce entidad_tipo, clave y snapshot.formato, y comentariosDe arma el hilo', () {
      expect(tipoDeFicha(FichaAccion.fromJson({'entidad_tipo': 'carga_combustible', 'entidad_id': 1, 'snapshot': {}})), TipoFicha.cargaCombustible);
      expect(tipoDeFicha(FichaAccion.fromJson({'clave': 'carga_combustible', 'entidad_id': 2, 'snapshot': {}})), TipoFicha.cargaCombustible);
      expect(tipoDeFicha(FichaAccion.fromJson({'entidad_tipo': 'otra', 'snapshot': {'formato': 'carga_combustible', 'id': 3}})), TipoFicha.cargaCombustible);

      expect(tipoDeFicha(FichaAccion.fromJson({'entidad_tipo': 'descarga_combustible', 'entidad_id': 4, 'snapshot': {}})), TipoFicha.descargaCombustible);
      expect(tipoDeFicha(FichaAccion.fromJson({'clave': 'descarga_combustible', 'entidad_id': 5, 'snapshot': {}})), TipoFicha.descargaCombustible);
      expect(tipoDeFicha(FichaAccion.fromJson({'entidad_tipo': 'otra', 'snapshot': {'formato': 'descarga_combustible', 'id': 6}})), TipoFicha.descargaCombustible);

      final cCarga = comentariosDe(FichaAccion.fromJson({'entidad_tipo': 'carga_combustible', 'entidad_id': 12, 'snapshot': {'id': 12, 'numero': 'Carga #12'}}));
      expect(cCarga?.tipo, 'carga_combustible');
      expect(cCarga?.id, 12);
      expect(cCarga?.titulo, 'Carga #12');

      final cDesc = comentariosDe(FichaAccion.fromJson({'entidad_tipo': 'descarga_combustible', 'entidad_id': 15, 'snapshot': {'id': 15, 'numero': 'Descarga #15'}}));
      expect(cDesc?.tipo, 'descarga_combustible');
      expect(cDesc?.id, 15);
      expect(cDesc?.titulo, 'Descarga #15');
    });
  });

  group('Herramienta Carga de combustible', () {
    testWidgets('muestra franja de saldo vivo, valida campos y envía multipart con foto_comprobante y cliente_uuid', (tester) async {
      _telefono(tester);
      final tmp = Directory.systemTemp.createTempSync('comb_carga_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final fotoFile = _crearFotoPrueba(tmp, 'comp_carga');
      camaraDePrueba = (_, __, ___) async => XFile(fotoFile.path);

      final enviados = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          enviados.add(r);
          if (r.url.path.endsWith('/carga-combustible/inicio')) {
            return respuestaJson({
              'ok': true,
              'usuario': 7,
              'puede': {'ver': true, 'solicitar': true, 'verificar': false, 'aprobar': false},
              'depositos': [_deposito(id: 1, nombre: 'Galpón Central', gas: 450, die: 320)],
              'tipos': {'gasolina': 'Gasolina', 'diesel': 'Diésel'},
              'monedas': {'USD': r'$ USD', 'VES': 'Bs'},
              'pendientes': [],
              'conv': 80,
            });
          }
          if (r.url.path.endsWith('/carga-combustible') && r.method == 'POST') {
            return respuestaJson({
              'ok': true,
              'id': 33,
              'msg': 'Solicitud #33 creada.',
              'estado': _estadoCarga(id: 33, litros: 150.5, tipoComb: 'diesel', proveedor: 'Cisterna Norte', monto: 210),
            });
          }
          if (r.url.path.endsWith('/carga-combustible/pendientes')) {
            return respuestaJson({
              'ok': true,
              'depositos': [_deposito(id: 1, nombre: 'Galpón Central', gas: 450, die: 320)],
              'pendientes': [_estadoCarga(id: 33, litros: 150.5, tipoComb: 'diesel', proveedor: 'Cisterna Norte', monto: 210)],
            });
          }
          return respuestaJson({'ok': true});
        }),
      );

      await tester.pumpWidget(MaterialApp(home: CargaCombustiblePantalla(api: api, conv: 80)));
      await tester.pumpAndSettle();

      // Franja superior con saldos vivos.
      final franja = find.byKey(const ValueKey('comb_franja_depositos'));
      expect(franja, findsOneWidget);
      expect(find.descendant(of: franja, matching: find.text('Gasolina: 450,00 L')), findsOneWidget);
      expect(find.descendant(of: franja, matching: find.text('Diésel: 320,00 L')), findsOneWidget);

      // Si intenta enviar vacío, no hace POST.
      await tester.tap(find.byKey(const ValueKey('cc_enviar')));
      await tester.pumpAndSettle();
      expect(enviados.where((e) => e.method == 'POST'), isEmpty);

      // Completa el formulario.
      await tester.tap(find.byKey(const ValueKey('cc_tipo_diesel')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('cc_litros')), '150.5');
      await tester.pump();
      expect(find.textContaining('Al aprobar: 470,50 L'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('cc_origen')), 'Cisterna Norte');
      await tester.enterText(find.byKey(const ValueKey('cc_monto')), '210');
      await tester.enterText(find.byKey(const ValueKey('cc_obs')), 'Factura F-099');
      await tester.ensureVisible(find.byKey(const ValueKey('cc_foto_comprobante')));
      await tester.tap(find.byKey(const ValueKey('cc_foto_comprobante')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('cc_enviar')));
      await _esperarDisco(tester, () => enviados.any((r) => r.method == 'POST' && r.url.path.endsWith('/carga-combustible')));
      await tester.pumpAndSettle();

      final post = enviados.firstWhere((r) => r.method == 'POST' && r.url.path.endsWith('/carga-combustible'));
      expect(_campoMultipart(post.body, 'lugar_id'), '1');
      expect(_campoMultipart(post.body, 'tipo_combustible'), 'diesel');
      expect(_campoMultipart(post.body, 'litros'), '150.50');
      expect(_campoMultipart(post.body, 'origen_proveedor'), 'Cisterna Norte');
      expect(_campoMultipart(post.body, 'monto_total'), '210.00');
      expect(_campoMultipart(post.body, 'moneda'), 'USD');
      expect(_campoMultipart(post.body, 'observacion'), 'Factura F-099');
      expect(_campoMultipart(post.body, 'conv'), '80');
      expect(_campoMultipart(post.body, 'cliente_uuid'), matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(_tieneArchivoMultipart(post.body, 'foto_comprobante'), isTrue);

      // Cambia a la pestaña Solicitudes y pinta Carga #33.
      expect(find.text('Carga #33'), findsOneWidget);
    });

    testWidgets('si solo verifica/aprueba abre directo en Solicitudes y exige 3+ letras al rechazar', (tester) async {
      _telefono(tester);
      final posts = <http.Request>[];
      var lista = [
        _estadoCarga(
          id: 21,
          estado: 'solicitada',
          acciones: const [
            {'clave': 'verificar', 'etiqueta': 'Verificar (Operaciones)', 'estilo': 'principal', 'pregunta': 'Obs verificación', 'ayuda': 'Pasa a Dirección.', 'obligatoria': false},
            {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'ayuda': 'Queda cerrada.', 'obligatoria': true},
          ],
        ),
        _estadoCarga(
          id: 22,
          estado: 'verificada',
          estadoLabel: 'Por aprobar (Dirección)',
          acciones: const [
            {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'ayuda': 'No sumará litros.', 'obligatoria': true},
          ],
        ),
      ];

      final api = Api(
        cliente: MockClient((r) async {
          if (r.method == 'POST') posts.add(r);
          if (r.url.path.endsWith('/carga-combustible/inicio')) {
            return respuestaJson({
              'ok': true,
              'usuario': 9,
              'puede': {'ver': true, 'solicitar': false, 'verificar': true, 'aprobar': true},
              'depositos': [_deposito(id: 1, nombre: 'Galpón Central', gas: 450, die: 320)],
              'tipos': {'gasolina': 'Gasolina', 'diesel': 'Diésel'},
              'monedas': {'USD': r'$ USD', 'VES': 'Bs'},
              'pendientes': lista,
              'conv': 80,
            });
          }
          if (r.url.path.endsWith('/carga-combustible/21/verificar')) {
            final act = _estadoCarga(id: 21, estado: 'verificada', estadoLabel: 'Por aprobar (Dirección)', acciones: const []);
            lista = [act, lista[1]];
            return respuestaJson({'ok': true, 'msg': 'Carga #21 verificada.', 'estado': act});
          }
          if (r.url.path.endsWith('/carga-combustible/22/rechazar')) {
            final act = _estadoCarga(id: 22, estado: 'rechazada', estadoLabel: 'Rechazada', acciones: const []);
            lista = [lista[0], act];
            return respuestaJson({'ok': true, 'msg': 'Carga #22 rechazada.', 'estado': act});
          }
          if (r.url.path.endsWith('/carga-combustible/pendientes')) {
            return respuestaJson({
              'ok': true,
              'depositos': [_deposito(id: 1, nombre: 'Galpón Central', gas: 450, die: 320)],
              'pendientes': lista,
            });
          }
          return respuestaJson({'ok': true});
        }),
      );

      await tester.pumpWidget(MaterialApp(home: CargaCombustiblePantalla(api: api, conv: 80)));
      await tester.pumpAndSettle();

      // Sin pestaña "Nueva solicitud", directo en la lista.
      expect(find.byKey(const ValueKey('cc_tab_nueva')), findsNothing);
      expect(find.text('Carga #21'), findsOneWidget);

      // Verificar #21.
      await tester.tap(find.byKey(const ValueKey('comb_accion_21_verificar')));
      await tester.pumpAndSettle();
      expect(find.text('Pasa a Dirección.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('comb_hoja_texto')), 'Todo conforme');
      await tester.tap(find.byKey(const ValueKey('comb_hoja_confirmar')));
      await tester.pumpAndSettle();

      expect(posts.length, 1);
      expect(posts.first.url.path, endsWith('/carga-combustible/21/verificar'));
      expect(posts.first.bodyFields['observacion'], 'Todo conforme');

      // Rechazar #22 exige >= 3 letras.
      final btnRechazar22 = find.byKey(const ValueKey('comb_accion_22_rechazar'));
      await tester.dragUntilVisible(btnRechazar22, find.byType(ListView).first, const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(btnRechazar22);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('comb_hoja_texto')), 'no');
      await tester.tap(find.byKey(const ValueKey('comb_hoja_confirmar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('comb_hoja_error')), findsOneWidget);
      expect(posts.length, 1);

      await tester.enterText(find.byKey(const ValueKey('comb_hoja_texto')), 'Guía ilegible');
      await tester.tap(find.byKey(const ValueKey('comb_hoja_confirmar')));
      await tester.pumpAndSettle();
      expect(posts.length, 2);
      expect(posts[1].url.path, endsWith('/carga-combustible/22/rechazar'));
      expect(posts[1].bodyFields['motivo'], 'Guía ilegible');
    });
  });

  group('Herramienta Descarga de combustible', () {
    Map<String, dynamic> inicioDescarga() => {
          'ok': true,
          'usuario': 7,
          'puede': {'ver': true, 'solicitar': true, 'verificar': true, 'aprobar': true},
          'depositos': [_deposito(id: 1, nombre: 'Galpón Central', gas: 450, die: 320)],
          'vehiculos': [
            {'id': 1, 'placa': 'AB123CD', 'nombre': 'Toyota Hilux', 'combustible': 'gasolina', 'combustible_label': 'Gasolina', 'detalle': 'Camioneta'},
            {'id': 2, 'placa': 'NPR01', 'nombre': 'Chevrolet NPR', 'combustible': 'diesel', 'combustible_label': 'Diésel', 'detalle': 'Camión'},
          ],
          'origenes': {'deposito': 'Depósito de la empresa', 'bomba': 'Bomba de gasolina', 'reserva_propia': 'Reserva propia'},
          'tipos': {'gasolina': 'Gasolina', 'diesel': 'Diésel'},
          'monedas': {'USD': r'$ USD', 'VES': 'Bs'},
          'pendientes': [],
          'conv': 80,
        };

    testWidgets('depósito usa clave "deposito", valida saldo disponible y autoselecciona combustible del vehículo', (tester) async {
      _telefono(tester);
      final posts = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          if (r.method == 'POST') posts.add(r);
          if (r.url.path.endsWith('/descarga-combustible/inicio')) return respuestaJson(inicioDescarga());
          if (r.url.path.endsWith('/descarga-combustible') && r.method == 'POST') {
            return respuestaJson({
              'ok': true,
              'id': 41,
              'msg': 'Descarga #41 creada.',
              'estado': _estadoDescarga(id: 41, estado: 'solicitada', estadoLabel: 'Por verificar (Operaciones)'),
            });
          }
          if (r.url.path.endsWith('/descarga-combustible/pendientes')) {
            return respuestaJson({'ok': true, 'depositos': inicioDescarga()['depositos'], 'pendientes': []});
          }
          return respuestaJson({'ok': true});
        }),
      );

      await tester.pumpWidget(MaterialApp(home: DescargaCombustiblePantalla(api: api, conv: 80)));
      await tester.pumpAndSettle();

      // Busca el Chevrolet NPR (Diésel) y al tocarlo autoselecciona Diésel.
      await tester.ensureVisible(find.byKey(const ValueKey('dc_buscar_veh')));
      await tester.enterText(find.byKey(const ValueKey('dc_buscar_veh')), 'NPR');
      await tester.pump();
      expect(find.byKey(const ValueKey('dc_veh_2')), findsOneWidget);
      expect(find.byKey(const ValueKey('dc_veh_1')), findsNothing);

      await tester.ensureVisible(find.byKey(const ValueKey('dc_veh_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dc_veh_2')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Usa Diésel'), findsOneWidget);

      // Si supera saldo de Diésel (320 L), muestra saldo insuficiente y bloquea envío.
      await tester.ensureVisible(find.byKey(const ValueKey('dc_litros')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dc_litros')), '500');
      await tester.pump();
      expect(find.byKey(const ValueKey('dc_saldo_mal')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dc_enviar')));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);

      // Monto válido -> envía con origen_tipo = "deposito" (clave real de producción).
      await tester.ensureVisible(find.byKey(const ValueKey('dc_litros')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dc_litros')), '80');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('dc_enviar')));
      await tester.pumpAndSettle();

      expect(posts.length, 1);
      expect(_campoMultipart(posts.first.body, 'origen_tipo'), 'deposito');
      expect(_campoMultipart(posts.first.body, 'lugar_id'), '1');
      expect(_campoMultipart(posts.first.body, 'destino_tipo'), 'vehiculo');
      expect(_campoMultipart(posts.first.body, 'vehiculo_id'), '2');
      expect(_campoMultipart(posts.first.body, 'tipo_combustible'), 'diesel');
      expect(_campoMultipart(posts.first.body, 'litros'), '80.00');
    });

    testWidgets('bomba exige gasto y ambas fotos (foto_bomba y foto_litraje), y destino otro exige >= 3 letras', (tester) async {
      _telefono(tester);
      final tmp = Directory.systemTemp.createTempSync('comb_desc_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      var nFoto = 0;
      camaraDePrueba = (_, __, ___) async => XFile(_crearFotoPrueba(tmp, 'foto_${++nFoto}').path);

      final posts = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          if (r.method == 'POST') posts.add(r);
          if (r.url.path.endsWith('/descarga-combustible/inicio')) return respuestaJson(inicioDescarga());
          if (r.url.path.endsWith('/descarga-combustible') && r.method == 'POST') {
            return respuestaJson({
              'ok': true,
              'id': 42,
              'msg': 'Descarga #42 creada.',
              'estado': _estadoDescarga(
                id: 42,
                estado: 'solicitada',
                estadoLabel: 'Por verificar (Operaciones)',
                origenTipo: 'bomba',
                origenLabel: 'Bomba: E/S La Paz',
                destinoTipo: 'otro',
                destinoLabel: 'Planta eléctrica',
                litros: 45,
                tipoComb: 'gasolina',
                montoGastado: 22.5,
              ),
            });
          }
          if (r.url.path.endsWith('/descarga-combustible/pendientes')) {
            return respuestaJson({'ok': true, 'depositos': inicioDescarga()['depositos'], 'pendientes': []});
          }
          return respuestaJson({'ok': true});
        }),
      );

      await tester.pumpWidget(MaterialApp(home: DescargaCombustiblePantalla(api: api, conv: 80)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dc_origen_bomba')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dc_estacion')), 'E/S La Paz');

      await tester.ensureVisible(find.byKey(const ValueKey('dc_dest_otro')));
      await tester.tap(find.byKey(const ValueKey('dc_dest_otro')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dc_destino_otro')), 'ab');
      await tester.enterText(find.byKey(const ValueKey('dc_litros')), '45');
      await tester.enterText(find.byKey(const ValueKey('dc_monto')), '22.5');

      // Bloquea si falta texto >= 3 letras o faltan fotos.
      await tester.tap(find.byKey(const ValueKey('dc_enviar')));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('dc_destino_otro')), 'Planta eléctrica');
      await tester.pumpAndSettle();

      // Toma solo foto bomba -> aún falta foto_litraje.
      await tester.ensureVisible(find.byKey(const ValueKey('dc_foto_bomba')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dc_foto_bomba')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dc_enviar')));
      await tester.pumpAndSettle();
      expect(posts, isEmpty);

      // Toma foto litraje -> envía ambas.
      await tester.ensureVisible(find.byKey(const ValueKey('dc_foto_litraje')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dc_foto_litraje')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dc_enviar')));
      await _esperarDisco(tester, () => posts.any((r) => r.url.path.endsWith('/descarga-combustible')));
      await tester.pumpAndSettle();

      expect(posts.length, 1);
      final post = posts.first;
      expect(_campoMultipart(post.body, 'origen_tipo'), 'bomba');
      expect(_campoMultipart(post.body, 'estacion_nombre'), 'E/S La Paz');
      expect(_campoMultipart(post.body, 'destino_tipo'), 'otro');
      expect(_campoMultipart(post.body, 'destino_otro'), 'Planta eléctrica');
      expect(_campoMultipart(post.body, 'monto_gastado'), '22.50');
      expect(_campoMultipart(post.body, 'moneda'), 'USD');
      expect(_tieneArchivoMultipart(post.body, 'foto_bomba'), isTrue);
      expect(_tieneArchivoMultipart(post.body, 'foto_litraje'), isTrue);
      expect(_campoMultipart(post.body, 'cliente_uuid'), matches(RegExp(r'^[0-9a-f-]{36}$')));
    });
  });

  group('Fichas interactivas en burbuja del chat', () {
    testWidgets('consulta estados en lote y actualiza tarjeta al ejecutar acción', (tester) async {
      _telefono(tester);
      final llamadas = <String>[];
      final idsBatched = <String>[];
      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add('${r.method} ${r.url.path}');
          if (r.url.path.endsWith('/carga-combustible/estados')) {
            idsBatched.add(r.url.queryParameters['ids'] ?? '');
            return respuestaJson({
              'ok': true,
              'estados': {
                '11': _estadoCarga(
                  id: 11,
                  litros: 120,
                  acciones: const [
                    {'clave': 'verificar', 'etiqueta': 'Verificar (Operaciones)', 'estilo': 'principal', 'pregunta': 'Obs de verificación', 'ayuda': 'Pasa a Dirección para aprobar 120,00 L.', 'obligatoria': false},
                    {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'ayuda': 'Queda cerrada.', 'obligatoria': true},
                  ],
                ),
                '12': _estadoCarga(id: 12, estado: 'verificada', estadoLabel: 'Por aprobar (Dirección)', litros: 200),
              },
            });
          }
          if (r.url.path.endsWith('/carga-combustible/11/verificar')) {
            return respuestaJson({
              'ok': true,
              'msg': 'Carga #11 verificada.',
              'estado': _estadoCarga(
                id: 11,
                estado: 'verificada',
                estadoLabel: 'Por aprobar (Dirección)',
                color: '#1d4ed8',
                fondo: '#dbeafe',
                litros: 120,
                acciones: const [],
              ),
            });
          }
          return respuestaJson({'ok': true});
        }),
      );

      final f11 = FichaAccion.fromJson({'entidad_tipo': 'carga_combustible', 'entidad_id': 11, 'snapshot': _estadoCarga(id: 11, litros: 120)});
      final f12 = FichaAccion.fromJson({'clave': 'carga_combustible', 'entidad_id': 12, 'snapshot': _estadoCarga(id: 12, litros: 200)});

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                TarjetaFicha(ficha: f11, contexto: ContextoFicha(api: api)),
                TarjetaFicha(ficha: f12, contexto: ContextoFicha(api: api)),
              ],
            ),
          ),
        ),
      ));

      // Espera el debounce de 350 ms del lote.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final batchCalls = llamadas.where((l) => l.startsWith('GET /api/chat/v1/carga-combustible/estados')).toList();
      expect(batchCalls, hasLength(1));
      expect(idsBatched, ['11,12']);

      expect(find.byKey(const ValueKey('comb_accion_11_verificar')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('comb_accion_11_verificar')));
      await tester.pumpAndSettle();

      expect(find.text('Pasa a Dirección para aprobar 120,00 L.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('comb_hoja_texto')), 'Litros validados');
      await tester.tap(find.byKey(const ValueKey('comb_hoja_confirmar')));
      await tester.pumpAndSettle();

      expect(llamadas.any((l) => l == 'POST /api/chat/v1/carga-combustible/11/verificar'), isTrue);
      expect(find.text('Por aprobar (Dirección)'), findsWidgets);
      expect(find.byKey(const ValueKey('comb_accion_11_verificar')), findsNothing);
    });

    testWidgets('pinta delta de saldo, miniaturas que abren visor, pasos, modo nocturno y escala 1.3x a 360dp sin desbordar', (tester) async {
      _angosto360(tester);
      Apariencia.instancia.ponerModo('nocturno');

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/descarga-combustible/estados')) {
            return respuestaJson({
              'ok': true,
              'estados': {
                '50': _estadoDescarga(
                  id: 50,
                  estado: 'verificada',
                  estadoLabel: 'Por aprobar (Dirección)',
                  color: '#1d4ed8',
                  fondo: '#dbeafe',
                  saldoAntes: 320,
                  saldoDespues: 240,
                  fotos: const [
                    {'label': 'Bomba', 'ruta': 'uploads/combustible_solicitudes/b50.jpg'},
                    {'label': 'Litraje', 'ruta': 'uploads/combustible_solicitudes/l50.jpg'},
                  ],
                  acciones: const [
                    {'clave': 'aprobar', 'etiqueta': 'Aprobar y descargar del depósito', 'estilo': 'verde', 'pregunta': 'Nota de aprobación', 'ayuda': 'Se descontarán 80,00 L.', 'obligatoria': false},
                    {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': 'Motivo del rechazo', 'ayuda': 'No descuenta.', 'obligatoria': true},
                  ],
                ),
              },
            });
          }
          return respuestaJson({'ok': true});
        }),
      );

      final ficha = FichaAccion.fromJson({
        'entidad_tipo': 'descarga_combustible',
        'entidad_id': 50,
        'snapshot': _estadoDescarga(
          id: 50,
          saldoAntes: 320,
          saldoDespues: 240,
          fotos: const [
            {'label': 'Bomba', 'ruta': 'uploads/combustible_solicitudes/b50.jpg'},
            {'label': 'Litraje', 'ruta': 'uploads/combustible_solicitudes/l50.jpg'},
          ],
        ),
      });

      await tester.pumpWidget(MaterialApp(
        theme: Apariencia.instancia.temaMaterial,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api)),
            ),
          ),
        ),
      ));

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('Descarga #50'), findsOneWidget);
      expect(find.text('Saldo depósito: 320,00 L → 240,00 L'), findsOneWidget);
      expect(find.text('Aprobar y descargar del depósito'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tocar miniatura abre VisorImagenes.
      await tester.ensureVisible(find.byKey(const ValueKey('comb_foto_0')));
      await tester.tap(find.byKey(const ValueKey('comb_foto_0')));
      await tester.pumpAndSettle();
      expect(find.byType(VisorImagenes), findsOneWidget);
      expect(find.text('Bomba'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Abrir hoja inferior en 360dp @ 1.3x tampoco desborda.
      await tester.ensureVisible(find.byKey(const ValueKey('comb_accion_50_aprobar')));
      await tester.tap(find.byKey(const ValueKey('comb_accion_50_aprobar')));
      await tester.pumpAndSettle();
      expect(find.text('Se descontarán 80,00 L.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
