import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/compra_telefono_estado.dart';
import 'package:chat_ghm/modelos/util.dart';
import 'package:chat_ghm/pantallas/compra_telefono.dart';
import 'package:chat_ghm/pantallas/inventario_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Verificar y cargar como compra» NATIVO (app 0.9.7, 28 oct 2026), contra lo que contestan `InventarioPanelController`
// y `App\Compras\CompraEnTelefono` por `mi-panel/inventario/carga/{id}/compra*` (`CompraEnTelefonoAppTest` en el
// servidor). La cuenta la hace el servidor: el simulado de aquí la hace con lo que se le manda, como el de verdad.

/// Una línea del borrador (`CompraEnTelefono::linea`): 3 cajas de 6 a $60 la caja, declaradas por la tienda.
Map<String, dynamic> lineaJson({int variacion = 501, String nombre = 'Aceite 20W50 galón', String? declarado = '3 cajas × 6 = 18 u'}) => {
      'variation_id': variacion,
      'product_id': 77,
      'nombre': nombre,
      'sku': 'AC-20',
      'foto': null,
      'unidad': 'Und',
      'stock': 12.0,
      'declarado': declarado,
      'ultima': {'precio_unidad': 10.0, 'descuento': 0.0},
      'sugeridas': {'caja': 6.0, 'bulto': null},
      'empaque': 'caja',
      'uds': 6.0,
      'cajas': 3.0,
      'precio': 60.0,
      'desc_tipo': 'pct',
      'desc_valor': 0,
      'gasto_fijo': 6.0,
      'litros_u': 0.946,
      'peso_u': 0,
    };

/// El borrador (`GET …/compra`).
Map<String, dynamic> borradorJson({String? noSoportado, Map<String, dynamic>? limites}) => {
      'success': true,
      'no_soportado': noSoportado,
      'solicitud': {'id': 9, 'numero': 'SC-0009', 'version': '2026-10-28 08:43:12', 'tienda': 'GHMOIL', 'pidio': 'Ana Pérez'},
      'proveedor': {'id': 40, 'nombre': 'Distribuidora Andina', 'empresa': '', 'plazo': 15, 'plazo_tipo': 'days'},
      'ref_sugerida': 'C-2026-0100',
      'correlativo': 'F-000981',
      'fecha': '2026-10-28T08:45',
      'notas': 'Llegó una caja abollada',
      'tasas': {'bcv': 'BCV', 'euro': 'Euro', 'usdt': 'USDT'},
      'repartos': {'valor': 'Valor', 'litros': 'Litros', 'peso': 'Peso', 'unidades': 'Unidades'},
      'empaques': {'caja': 'Caja', 'bulto': 'Bulto', 'unidad': 'Unidad'},
      'lineas': [lineaJson()],
      'omitidas': [],
      'adjuntos_tienda': [],
      'limites': limites ?? {'max': 4, 'bytes': 5000000, 'max_nombre': 150, 'ext_documento': ['pdf', 'jpg', 'jpeg', 'png'], 'ext_foto': ['jpg', 'jpeg', 'png', 'webp']},
    };

/// La cuenta (`…/compra/calcular`) con lo que se le manda: precio menos descuento por empaque, por cuántos, y el pronto
/// pago en %. Lo justo para que la pantalla enseñe lo que diría el servidor.
Map<String, dynamic> cuenta(Map<String, dynamic> d) {
  final lineas = <Map<String, dynamic>>[];
  var bruto = 0.0, descuento = 0.0, total = 0.0, unidades = 0.0, fijos = 0.0;
  for (final l in aListaDeMapas(d['lineas'])) {
    final precio = aNum(l['precio']);
    final cajas = aNum(l['cajas']);
    final uds = aTexto(l['empaque']) == 'unidad' ? 1.0 : aNum(l['uds']);
    final desc = aTexto(l['desc_tipo']) == 'monto' ? aNum(l['desc_valor']) : precio * aNum(l['desc_valor']) / 100;
    final costo = (precio - desc) * cajas;
    final u = cajas * uds;
    final fijoU = uds > 0 ? aNum(l['gasto_fijo']) / uds : 0.0;
    lineas.add({
      'unidades': u,
      'bruto': precio * cajas,
      'descuento': desc,
      'descuento_total': desc * cajas,
      'desc_pct': precio > 0 ? desc / precio * 100 : 0,
      'pronto_pago': 0,
      'costo_total': costo,
      'costo_unit': u > 0 ? costo / u : 0,
      'gasto_fijo_unit': fijoU,
      'gasto_adicional_unit': 0,
      'costo_final_unit': u > 0 ? costo / u + fijoU : 0,
      'litros': aNum(l['litros_u']) * u,
      'peso': aNum(l['peso_u']) * u,
      'sin_precio': precio <= 0,
    });
    bruto += precio * cajas;
    descuento += desc * cajas;
    total += costo;
    unidades += u;
    fijos += aNum(l['gasto_fijo']) * cajas;
  }
  final pronto = aMapa(d['pronto']);
  final pp = aTexto(pronto['tipo']) == 'pct' ? total * aNum(pronto['valor']) / 100 : aNum(pronto['valor']);
  final gasto = aNum(aMapa(d['gasto'])['monto']);
  return {
    'success': true,
    'lineas': lineas,
    'totales': {
      'productos': lineas.length,
      'unidades': unidades,
      'empaques': 3,
      'litros': 0,
      'peso': 0,
      'bruto': bruto,
      'descuento_productos': descuento,
      'pronto_pago': pp,
      'total_proveedor': total - pp,
      'gastos_fijos': fijos,
      'gasto_adicional': gasto,
      'costo_con_gastos': total - pp + fijos + gasto,
      'total_descuento': descuento + pp,
    },
    'reparto_usado': aTexto(aMapa(d['gasto'])['reparto']),
    'reparto_aviso': null,
    'pronto_base': total,
    'pronto_malo': false,
  };
}

/// La hoja de la carga (`EnMiPanel::detalle`), con el paso que abre su flujo.
Map<String, dynamic> cargaJson({Map<String, dynamic>? compra}) => {
      'success': true,
      'id': 9,
      'numero': 'SC-0009',
      'tienda': 'GHMOIL',
      'contraparte_et': 'Proveedor',
      'contraparte': 'Distribuidora Andina',
      'documento_et': 'Factura',
      'documento': 'F-000981',
      'compra': compra == null ? '' : 'C-0100',
      'solicitante': 'Ana Pérez',
      'estado': compra == null ? 'Solicitada' : 'Verificada',
      'estado_clave': compra == null ? 'solicitada' : 'verificada',
      'estado_color': 'info',
      'estado_detalle': '',
      'presidencia': '',
      'presidencia_hecho': false,
      'productos': 1,
      'unidades': '18',
      'fecha': '28/10/2026 8:00 am',
      'hace': 'hace 1 h',
      'acciones': compra == null
          ? [
              {'clave': 'verificar', 'etiqueta': '📋 Verificar y cargar como compra', 'estilo': 'principal', 'enlace': '/purchases/create?solicitud_carga=9', 'pide_texto': false},
            ]
          : [],
      'link': '/solicitudes-carga/9',
      'lineas': [
        {'producto': 'Aceite 20W50 galón', 'sku': 'AC-20', 'cantidad': '3 cajas de 6 und.'},
      ],
      'nota': '',
      'historial': [],
      if (compra != null)
        'compra_detalle': {
          'ref': 'C-0100',
          'fecha': '28/10/2026',
          'estado': 'Pendiente',
          'factura': 'F-000981',
          'notas': '',
          'lineas': [],
          'totales': [],
          'gastos': [],
          ...compra,
        },
    };

/// El servidor simulado: contesta cada ruta del flujo como el de verdad (la cuenta con lo que se le manda).
MockClient servidor(List<http.Request> pedidas, {Map<String, dynamic>? borrador, http.Response Function(http.Request r)? alGuardar}) =>
    MockClient((r) async {
      pedidas.add(r);
      final p = r.url.path;
      if (p.endsWith('/compra/calcular')) return respuestaJson(cuenta(jsonDecode(r.body) as Map<String, dynamic>));
      if (p.endsWith('/compra/proveedores')) {
        return respuestaJson({
          'success': true,
          'proveedores': [
            {'id': 41, 'nombre': 'Lubricantes del Oriente', 'empresa': 'LUBORIENTE C.A.', 'plazo': 30, 'plazo_tipo': 'days'},
          ],
        });
      }
      if (p.endsWith('/compra/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {'product_id': 78, 'variation_id': 502, 'nombre': 'Filtro de aceite', 'sku': 'FA-1', 'foto': null},
          ],
        });
      }
      if (p.endsWith('/compra/producto')) {
        return respuestaJson({'success': true, 'linea': lineaJson(variacion: aInt(r.url.queryParameters['variation_id']), nombre: 'Filtro de aceite', declarado: null)});
      }
      if (p.endsWith('/compra') && r.method == 'GET') return respuestaJson(borrador ?? borradorJson());
      if (p.endsWith('/compra') && r.method == 'POST') {
        return alGuardar?.call(r) ??
            respuestaJson({
              'success': true,
              'msg': 'Compra C-0100 creada: queda pendiente de pasar a Recibido.',
              'compra': 'C-0100',
              'detalle': cargaJson(compra: {}),
            });
      }
      return respuestaJson(cargaJson());
    });

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// El campo `datos` (el JSON de lo escrito) de un formulario multipart.
Map<String, dynamic> datosDe(http.Request envio) {
  final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
  final m = RegExp(r'name="datos"(?:\r\n[^\r\n]+)*\r\n\r\n(.*?)\r\n--', dotAll: true).firstMatch(cuerpo);
  return jsonDecode(m!.group(1)!) as Map<String, dynamic>;
}

void main() {
  group('Lo que la web hace sin preguntar al servidor', () {
    test('lo tecleado se lee como la web (no como leerMonto) y vuelve al recuadro sin miles', () {
      expect(numCompra('1.234,50'), 1234.5);
      expect(numCompra('1,234.50'), 1234.5);
      expect(numCompra('0,946'), 0.946);
      expect(numCompra('0.946'), 0.946, reason: 'litros: «0.946» no son 946');
      expect(numCompra('12,3456'), 12.3456, reason: 'sin redondear a céntimos: precios por unidad de 4 decimales');
      expect(numCompra('5,'), 5);
      expect(numCompra(''), 0);
      expect(numCompra('abc'), 0);
      expect(enCaja(60), '60');
      expect(enCaja(0.946), '0,946');
      expect(enCaja(1234.5), '1234,5', reason: 'sin miles dentro del recuadro');
      expect(enCaja(0), '');
      expect(cantCompra(1000), '1.000');
      expect(cantCompra(2.5), '2,5');
      expect(usdCompra(1234.5), '\$1.234,50');
      expect(detalleLinea(lineaJson()), '3 bultos × 6 u · \$60,00 el bulto');
      expect(detalleLinea({...lineaJson(), 'empaque': 'unidad', 'cajas': 18, 'precio': 10, 'desc_valor': 10}), '18 u · \$10,00 c/u · −10 %');
      expect(detalleLinea({...lineaJson(), 'cajas': 1, 'precio': 0, 'desc_tipo': 'monto', 'desc_valor': 0}), '1 bulto × 6 u · sin precio');
    });

    // 14 nov 2026, todo es bulto: la caja se llama bulto, solo se ofrecen Bulto y Unidad, y el stock va como lo maneja la tienda.
    test('los empaques que se ofrecen: los del servidor (Bulto y Unidad), y el bulto viejo solo en la línea que lo trae', () {
      expect(empaquesAOfrecer({'caja': 'Bulto', 'unidad': 'Unidad'}, 'caja'), {'caja': 'Bulto', 'unidad': 'Unidad'});
      expect(empaquesAOfrecer({'caja': 'Bulto', 'unidad': 'Unidad'}, 'bulto').keys.toList(), ['caja', 'bulto', 'unidad']);
      expect(empaquesAOfrecer(null, 'caja').keys.toList(), ['caja', 'bulto', 'unidad'], reason: 'un servidor de antes no los manda');
      expect(empaquesTexto['caja']!.$2, 'bultos');
    });

    test('el stock de la tienda como se maneja (`stock_texto`), o el número y su unidad de un servidor de antes', () {
      expect(stockEnTienda({...lineaJson(), 'stock_texto': '266 bultos 1x6 y 4 sueltas'}), 'Stock en la tienda: 266 bultos 1x6 y 4 sueltas');
      expect(stockEnTienda(lineaJson()), 'Stock en la tienda: 12 Und');
      expect(stockEnTienda({...lineaJson(), 'stock': null}), '');
    });

    test('cambiar de empaque conserva el precio por unidad, como «Agregar compra»', () {
      final l = lineaJson();
      cambiarEmpaqueDe(l, 'unidad');
      expect(l['empaque'], 'unidad');
      expect(l['cajas'], 18, reason: '3 cajas de 6');
      expect(l['precio'], closeTo(10, 1e-9), reason: '\$60 la caja = \$10 la unidad');
      expect(l['gasto_fijo'], closeTo(1, 1e-9));
      cambiarEmpaqueDe(l, 'caja');
      expect(l['uds'], 6, reason: 'lo que trae la caja según la ficha');
      expect(l['cajas'], 3);
      expect(l['precio'], closeTo(60, 1e-9));

      // A bulto sin saber cuánto trae: el precio sigue por unidad hasta que se escriba.
      cambiarEmpaqueDe(l, 'unidad');
      cambiarEmpaqueDe(l, 'bulto');
      expect(l['pendiente'], isTrue);
      expect(l['uds'], 0);
      expect(ponerUdsDe(l, 12), isTrue, reason: 'la primera vez se rehacen los demás recuadros');
      expect(l['precio'], closeTo(120, 1e-9));
      expect(l['cajas'], 1, reason: '18 unidades = 1 bulto de 12');
      expect(ponerUdsDe(l, 10), isFalse, reason: 'después, solo lo que trae');
      expect(l['precio'], closeTo(120, 1e-9));
    });
  });

  group('El estado de la compra', () {
    test('abrir arma lo escrito desde el borrador; la cuenta la pide al servidor en JSON, y una vieja no pisa a la nueva', () async {
      final pedidas = <http.Request>[];
      var vez = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/calcular')) {
          // La primera tarda más que la segunda: llega después y no cuenta.
          if (++vez == 1) await Future<void>.delayed(const Duration(milliseconds: 80));
          return respuestaJson(cuenta(jsonDecode(r.body) as Map<String, dynamic>));
        }
        return respuestaJson(borradorJson());
      }));
      final e = CompraTelefonoEstado(api: api, local: AlmacenEnMemoria(), id: 9, miId: 3, espera: Duration.zero, esperaLocal: Duration.zero);
      await e.abrir();
      expect(pedidas.first.url.path, endsWith('/mi-panel/inventario/carga/9/compra'));
      expect(e.d['contact_id'], 40);
      expect(e.d['plazo'], 15, reason: 'el plazo del proveedor');
      expect(e.d['tasa'], '', reason: 'la negociación se elige: es obligatoria');
      expect(e.d['correlativo'], 'F-000981');
      expect(e.lineas.single['precio'], 60.0);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      e.lineas[0]['precio'] = 70.0;
      e.lineaCambiada(0);
      expect(e.esperando, isTrue, reason: 'el total se apaga mientras llega');
      await Future<void>.delayed(const Duration(milliseconds: 150));

      final calculos = pedidas.where((r) => r.url.path.endsWith('/calcular')).toList();
      expect(calculos, hasLength(2));
      expect(calculos.last.headers['content-type'], startsWith('application/json'));
      final enviado = jsonDecode(calculos.last.body) as Map<String, dynamic>;
      expect(enviado['lineas'][0]['precio'], 70.0);
      expect(enviado['lineas'][0]['litros_u'], 0.946, reason: 'números, con punto: nunca un texto con coma');
      expect(enviado['version'], '2026-10-28 08:43:12');
      expect(e.totales['total_proveedor'], 210.0, reason: 'la nueva (3 × \$70), no la vieja que llegó después');
      expect(e.esperando, isFalse);
      e.dispose();
    });

    test('lo escrito se guarda en el teléfono (sin los archivos), de quien mira, y al volver se ofrece seguir', () async {
      final local = AlmacenEnMemoria();
      final api = Api(cliente: MockClient((r) async => r.url.path.endsWith('/calcular')
          ? respuestaJson(cuenta(jsonDecode(r.body) as Map<String, dynamic>))
          : respuestaJson(borradorJson())));
      final e = CompraTelefonoEstado(api: api, local: local, id: 9, miId: 3, espera: Duration.zero, esperaLocal: Duration.zero);
      await e.abrir();
      expect(e.guardado, isNull);
      expect(e.sucio, isFalse);
      e.poner('tasa', 'usdt');
      e.poner('correlativo', 'F-1234');
      e.lineas[0]['precio'] = 66.0;
      e.lineaCambiada(0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(local.datos['ghm_compra_tel_3_9_20261028084312'], contains('F-1234'));
      e.dispose();

      final otra = CompraTelefonoEstado(api: api, local: local, id: 9, miId: 3, espera: Duration.zero);
      await otra.abrir();
      expect(otra.guardado, isNotNull);
      expect(otra.d['tasa'], '', reason: 'hasta «Seguir con ella», lo nuevo');
      otra.seguirGuardado();
      expect(otra.guardado, isNull);
      expect(otra.d['tasa'], 'usdt');
      expect(otra.d['correlativo'], 'F-1234');
      expect(otra.lineas.single['precio'], 66.0);
      expect(otra.sucio, isTrue);
      otra.dispose();

      final ajena = CompraTelefonoEstado(api: api, local: local, id: 9, miId: 4, espera: Duration.zero);
      await ajena.abrir();
      expect(ajena.guardado, isNull, reason: 'otra cuenta en el mismo teléfono no ve lo de esta');
      ajena.empezarDeNuevo();
      ajena.dispose();
    });

    test('cada paso pide lo que vuelve a mirar el servidor al guardar', () async {
      final api = Api(cliente: MockClient((r) async => r.url.path.endsWith('/calcular')
          ? respuestaJson(cuenta(jsonDecode(r.body) as Map<String, dynamic>))
          : respuestaJson(borradorJson())));
      final e = CompraTelefonoEstado(api: api, local: AlmacenEnMemoria(), id: 9, espera: Duration.zero, esperaLocal: Duration.zero);
      await e.abrir();
      expect(e.validarPaso(), 'Elige BCV, Euro o USDT.');
      expect(e.errores.keys, ['tasa'], reason: 'el proveedor y la fecha vienen de la solicitud');
      e.poner('tasa', 'bcv');
      expect(e.validarPaso(), isNull);

      e.irA(2);
      e.lineas[0]['uds'] = 0;
      expect(e.validarPaso(), '¿Cuántas unidades trae el bulto?');
      e.lineas[0]['uds'] = 6;
      e.lineas[0]['cajas'] = 0;
      expect(e.validarPaso(), 'Falta cuántos llegaron.');
      e.lineas[0]['cajas'] = 3;
      e.lineas[0]['desc_valor'] = 120;
      expect(e.validarPaso(), 'El descuento pasa del precio.');
      e.lineas[0]['desc_tipo'] = 'monto';
      e.lineas[0]['desc_valor'] = 59;
      expect(e.validarPaso(), isNull, reason: '\$59 de descuento sobre \$60 la caja');
      e.quitarLinea(0);
      expect(e.validarPaso(), 'La compra no tiene productos: agrega al menos uno.');
      e.dispose();
    });

    test('los archivos: cuántos, la extensión, el nombre y lo que pesa, con los límites del servidor', () async {
      final carpeta = Directory.systemTemp.createTempSync('compra_tel');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      File archivo(String nombre, int bytes) => File('${carpeta.path}/$nombre')..writeAsBytesSync(List<int>.filled(bytes, 7));
      final api = Api(cliente: MockClient((r) async => respuestaJson(borradorJson(
            limites: {'max': 2, 'bytes': 1000000, 'max_nombre': 20, 'ext_documento': ['pdf', 'jpg'], 'ext_foto': ['jpg', 'png']},
          ))));
      final e = CompraTelefonoEstado(api: api, local: AlmacenEnMemoria(), id: 9, espera: const Duration(hours: 1));
      await e.abrir();

      expect(e.agregarArchivos('docs', [archivo('notas.txt', 10)]), '«notas.txt» no se puede adjuntar aquí (pdf, jpg).');
      expect(e.agregarArchivos('docs', [archivo('grande.pdf', 1000001)]), '«grande.pdf» pasa de 1 MB.', reason: 'Media::uploadFile lo descartaría en silencio');
      expect(e.docs, isEmpty);
      expect(e.agregarArchivos('docs', [archivo('factura-del-proveedor-andina.pdf', 10)]), isNull);
      expect(e.docs.single.nombre, 'factura-del-prov.pdf', reason: 'el nombre, acortado a lo que cabe (con su extensión)');
      expect(e.agregarArchivos('fotos', [archivo('a.jpg', 5), archivo('b.png', 5), archivo('c.jpg', 5)]), 'Como máximo 2 fotos: se tomaron los primeros.');
      expect(e.fotos.map((f) => f.nombre), ['a.jpg', 'b.png']);
      e.quitarArchivo('fotos', 0);
      expect(e.fotos.map((f) => f.nombre), ['b.png']);
      e.dispose();
    });

    test('guardar manda «datos» en JSON y la factura y las fotos en documentos[] y fotos[]; lo rechazado lleva a su paso', () async {
      final pedidas = <http.Request>[];
      late http.Response respuesta;
      final api = Api(cliente: servidor(pedidas, alGuardar: (_) => respuesta));
      final carpeta = Directory.systemTemp.createTempSync('compra_tel');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      final pdf = File('${carpeta.path}/factura.pdf')..writeAsBytesSync([37, 80, 68, 70]);
      final foto = File('${carpeta.path}/mercancia.jpg')..writeAsBytesSync([1, 2, 3]);
      final local = AlmacenEnMemoria();
      final e = CompraTelefonoEstado(api: api, local: local, id: 9, miId: 3, espera: Duration.zero, esperaLocal: Duration.zero);
      await e.abrir();
      expect(e.agregarArchivos('docs', [pdf]), isNull);
      expect(e.agregarArchivos('fotos', [foto]), isNull);
      e.poner('tasa', 'usdt');
      e.irA(4);

      respuesta = respuestaJson({
        'success': false,
        'msg': 'Elige el tipo de negociación: BCV, Euro o USDT.',
        'errores': {
          'linea_0': {'paso': 2, 'msg': '¿Cuántas unidades trae la caja de «Aceite 20W50 galón»?'},
          'tasa': {'paso': 1, 'msg': 'Elige el tipo de negociación: BCV, Euro o USDT.'},
        },
      }, 422);
      expect(await e.guardar(), 'Elige el tipo de negociación: BCV, Euro o USDT.');
      expect(e.paso, 1, reason: 'al primer paso con error');
      expect(e.errores['linea_0'], contains('Cuántas unidades'));
      expect(e.guardando, isFalse);

      final envio = pedidas.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/compra'));
      expect(envio.url.path, endsWith('/mi-panel/inventario/carga/9/compra'));
      expect(envio.headers['content-type'], startsWith('multipart/form-data'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('name="documentos[]"; filename="factura.pdf"'));
      expect(cuerpo, contains('content-type: application/pdf'));
      expect(cuerpo, contains('name="fotos[]"; filename="mercancia.jpg"'));
      final datos = datosDe(envio);
      expect(datos['contact_id'], 40);
      expect(datos['tasa'], 'usdt');
      expect(datos['lineas'][0]['variation_id'], 501);
      expect(datos['gasto'], {'monto': 0, 'reparto': 'valor'});

      // Un cierre de caja pendiente (el 423 del bloqueo): se dice en Revisar.
      respuesta = respuestaJson({'success': false, 'msg': 'Tienes un cierre de caja pendiente.'}, 423);
      expect(await e.guardar(), 'Tienes un cierre de caja pendiente.');
      expect(e.paso, 4);
      expect(e.errores['general'], 'Tienes un cierre de caja pendiente.');

      // Una página de error del servidor.
      respuesta = http.Response('<html>Error</html>', 500);
      expect(await e.guardar(), 'El servidor no pudo guardarla (error 500).');

      respuesta = respuestaJson({'success': true, 'msg': 'Compra C-0100 creada: queda pendiente de pasar a Recibido.', 'compra': 'C-0100', 'detalle': cargaJson(compra: {})});
      e.tocado();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(local.datos['ghm_compra_tel_3_9_20261028084312'], isNotEmpty);
      expect(await e.guardar(), isNull);
      expect(e.guardada?['compra'], 'C-0100');
      expect(local.datos['ghm_compra_tel_3_9_20261028084312'], '', reason: 'guardada: lo del teléfono se olvida');
      e.dispose();
    });
  });

  group('La pantalla', () {
    testWidgets('los cuatro pasos: sin la negociación no pasa, el producto se edita en su hoja y lo que se paga va abajo', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CompraTelefonoPantalla(api: Api(cliente: servidor(pedidas)), id: 9, local: AlmacenEnMemoria(), miId: 3, numero: 'SC-0009')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Cargar la compra'), findsOneWidget);
      expect(find.text('SC-0009 · GHMOIL'), findsOneWidget);
      expect(find.text('Factura y fotos'), findsOneWidget);
      expect(find.text('Distribuidora Andina'), findsOneWidget);
      expect(find.text('El de la solicitud de la tienda'), findsOneWidget);
      expect(find.text('28/10/2026 • 8:45 a. m.'), findsOneWidget);
      expect(find.text('A pagar al proveedor'), findsOneWidget);
      expect(find.text('\$180,00'), findsOneWidget, reason: 'lo que se le paga, abajo: 3 cajas a \$60');

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Elige BCV, Euro o USDT.'), findsWidgets, reason: 'sin la negociación no pasa');
      expect(find.text('Tipo de negociación'), findsOneWidget, reason: 'sigue en la factura');
      await tester.ensureVisible(find.text('USDT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USDT'));
      await tester.pump();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      // Productos: la tarjeta, y su hoja.
      expect(find.text('Aceite 20W50 galón'), findsOneWidget);
      expect(find.text('3 bultos × 6 u · \$60,00 el bulto'), findsOneWidget);
      expect(find.text('AC-20 · Declaró 3 cajas × 6 = 18 u'), findsOneWidget);
      await tester.tap(find.text('Aceite 20W50 galón'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo llegó?'), findsOneWidget);
      expect(find.text('AC-20 · Stock en la tienda: 12 Und'), findsOneWidget);
      expect(find.text('Precio por bulto'), findsOneWidget);
      expect(find.text('Última compra a este proveedor: \$10,00 la unidad'), findsOneWidget);
      expect(find.text('= 18 unidades'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '60'), '70');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final calculo = jsonDecode(pedidas.lastWhere((r) => r.url.path.endsWith('/calcular')).body) as Map<String, dynamic>;
      expect(calculo['lineas'][0]['precio'], 70.0, reason: 'la cuenta la pide al servidor con lo escrito');
      expect(find.text('Total con descuento'), findsOneWidget);
      expect(find.text('\$210,00'), findsWidgets, reason: 'la hoja y lo de abajo, con la cuenta del servidor');
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('3 bultos × 6 u · \$70,00 el bulto'), findsOneWidget);

      // Gastos, con el resumen en los tres bloques.
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Gastos adicionales'), findsWidgets);
      expect(find.text('Repartir entre los productos por'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '12,5');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final conGasto = jsonDecode(pedidas.lastWhere((r) => r.url.path.endsWith('/calcular')).body) as Map<String, dynamic>;
      expect(conGasto['gasto'], {'monto': 12.5, 'reparto': 'valor'});
      await tester.dragUntilVisible(find.text('Al proveedor'), find.byType(SingleChildScrollView).first, const Offset(0, -200));
      expect(find.text('Lo que llegó'), findsOneWidget);
      expect(find.text('Al costo, no a la deuda'), findsOneWidget);
      expect(find.text('Total a pagar'), findsOneWidget);

      // Revisar y guardar.
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar compra pendiente'), findsOneWidget);
      expect(find.text('Factura y proveedor'), findsOneWidget);
      expect(find.text('USDT'), findsOneWidget, reason: 'la negociación elegida');
      expect(find.text('15 días'), findsOneWidget);
      expect(find.text('C-2026-0100 (la siguiente)'), findsOneWidget);
      expect(find.text('0 de la factura · 0 fotos'), findsOneWidget);

      // Atrás vuelve al paso anterior, no sale.
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('Repartir entre los productos por'), findsOneWidget);
    });

    testWidgets('agregar un producto buscándolo abre su hoja; cambiar el proveedor trae su plazo', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      await tester.pumpWidget(MaterialApp(home: CompraTelefonoPantalla(api: Api(cliente: servidor(pedidas)), id: 9)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.ensureVisible(find.text('Cambiar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar'));
      await tester.pumpAndSettle();
      expect(find.text('Cambiar el proveedor'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '🔎 Escribe al menos 2 letras'), 'lub');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/compra/proveedores'));
      expect(pedidas.last.url.queryParameters['q'], 'lub');
      await tester.tap(find.text('Lubricantes del Oriente'));
      await tester.pumpAndSettle();
      expect(find.text('LUBORIENTE C.A.'), findsOneWidget);
      expect(find.widgetWithText(TextField, '30'), findsOneWidget, reason: 'el plazo del proveedor elegido');

      await tester.ensureVisible(find.text('USDT'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('USDT'));
      await tester.pump();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('＋ Agregar producto'));
      await tester.pumpAndSettle();
      expect(find.text('Agregar un producto'), findsOneWidget);
      expect(find.text('Por nombre o código, de los de GHMOIL'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '🔎 Escribe al menos 2 letras'), 'filtro');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filtro de aceite'));
      await tester.pumpAndSettle();
      final pedido = pedidas.lastWhere((r) => r.url.path.endsWith('/compra/producto'));
      expect(pedido.url.queryParameters, {'variation_id': '502', 'proveedor': '41'}, reason: 'el precio de la última compra a ESTE proveedor');
      expect(find.text('¿Cómo llegó?'), findsOneWidget, reason: 'agregado, su hoja');
      await tester.tap(find.text('Listo'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Filtro de aceite'), findsOneWidget);
      expect(find.text('AC-20 · Agregado aquí'), findsOneWidget);
    });

    testWidgets('la compra a medio cargar en el teléfono se ofrece al volver', (tester) async {
      telefono(tester);
      final local = AlmacenEnMemoria();
      await local.guardar(
        'ghm_compra_tel_3_9_20261028084312',
        jsonEncode({
          't': '2026-10-28T09:05:00',
          'd': {...CompraTelefonoEstado.nuevo(borradorJson()), 'correlativo': 'F-7777', 'tasa': 'bcv'},
        }),
      );
      await tester.pumpWidget(MaterialApp(home: CompraTelefonoPantalla(api: Api(cliente: servidor([])), id: 9, local: local, miId: 3)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tienes esta compra a medio cargar en este teléfono (del 28/10/2026, 9:05 a. m.).'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'F-000981'), findsOneWidget, reason: 'hasta elegir, lo de la solicitud');
      await tester.tap(find.text('Seguir con ella'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'F-7777'), findsOneWidget);
      expect(find.text('Seguir con ella'), findsNothing);
    });

    testWidgets('lo que el flujo no lleva vuelve con su porqué (la hoja abre la web); una ya verificada, con el suyo', (tester) async {
      telefono(tester);
      ResultadoCompraTelefono? r;
      var respuesta = respuestaJson(borradorJson(noSoportado: 'Esta compra lleva el número de lote: cárgala en la pantalla completa.'));
      final api = Api(cliente: MockClient((_) async => respuesta));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async {
              r = await Navigator.of(c).push<ResultadoCompraTelefono>(MaterialPageRoute(builder: (_) => CompraTelefonoPantalla(api: api, id: 9)));
            },
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(r?.usarWeb, contains('número de lote'));
      expect(find.text('Cargar la compra'), findsNothing);

      respuesta = respuestaJson({'success': false, 'msg': 'Esta solicitud ya la verificó Luis Gómez.'}, 409);
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(r?.error, 'Esta solicitud ya la verificó Luis Gómez.');
      expect(r?.usarWeb, isNull);
    });

    testWidgets('desde la hoja de la carga: el botón abre el flujo; guardada, la hoja se repinta con su compra y la lista se pone al día', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      var cambios = 0;
      await tester.pumpWidget(MaterialApp(
        home: InventarioDetallePantalla(
          api: Api(cliente: servidor(pedidas)),
          tipo: 'carga',
          item: cargaJson(),
          paso: 'verificar',
          alCambiar: () => cambios++,
          local: AlmacenEnMemoria(),
          miId: 3,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Cargar la compra'), findsOneWidget, reason: 'el botón de la tarjeta abre el flujo en cuanto llega el detalle, como la web');
      expect(pedidas.map((r) => r.url.path), contains(endsWith('/mi-panel/inventario/carga/9/compra')));

      await tester.ensureVisible(find.text('BCV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BCV'));
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Guardar compra pendiente'));
      await tester.pumpAndSettle();

      final envio = pedidas.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/compra'));
      final datos = datosDe(envio);
      expect(datos['tasa'], 'bcv');
      expect(datos['contact_id'], 40);
      expect(datos['notas'], 'Llegó una caja abollada');
      expect(find.text('Cargar la compra'), findsNothing, reason: 'guardada, vuelve a la hoja');
      expect(find.text('Compra C-0100 creada: queda pendiente de pasar a Recibido.'), findsOneWidget);
      expect(find.text('Verificada'), findsOneWidget, reason: 'la hoja se repinta con el detalle que devuelve');
      expect(find.text('📋 Verificar y cargar como compra'), findsNothing);
      expect(cambios, 1, reason: 'la lista de detrás se pone al día');
    });
  });
}
