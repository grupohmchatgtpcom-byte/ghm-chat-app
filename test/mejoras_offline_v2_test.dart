import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/actualizador.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/bandeja_avisos.dart';
import 'package:chat_ghm/api/catalogo_offline.dart';
import 'package:chat_ghm/api/checkin_diario_offline.dart';
import 'package:chat_ghm/api/clientes_nuevos_offline.dart';
import 'package:chat_ghm/api/cobros_offline.dart';
import 'package:chat_ghm/api/compresor_fotos_offline.dart';
import 'package:chat_ghm/api/conteos_offline.dart';
import 'package:chat_ghm/api/descarga_segundo_plano.dart';
import 'package:chat_ghm/api/gestor_colas_offline.dart';
import 'package:chat_ghm/api/pdf_comprobante_offline.dart';
import 'package:chat_ghm/api/pos_offline.dart';
import 'package:chat_ghm/api/predespacho_offline.dart';
import 'package:chat_ghm/api/red_telefono.dart';
import 'package:chat_ghm/api/rutas_entrega_offline.dart';
import 'package:chat_ghm/api/sincronizador_offline.dart';
import 'package:chat_ghm/api/visitas_offline.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late AlmacenEnMemoria local;
  late File fotoStub1;
  late File fotoStub2;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('ghm_mejoras_offline_v2_');
    CatalogoOffline.carpetaDePrueba = Directory('${tmpDir.path}/catalogo')..createSync(recursive: true);
    VisitasOffline.carpetaDePrueba = Directory('${tmpDir.path}/visitas')..createSync(recursive: true);
    ColaPedidosOffline.carpetaDePrueba = Directory('${tmpDir.path}/pos_cola')..createSync(recursive: true);
    CobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros')..createSync(recursive: true);
    ColaCobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros_cola')..createSync(recursive: true);
    ConteosOffline.carpetaDePrueba = Directory('${tmpDir.path}/conteos')..createSync(recursive: true);
    ColaCheckinDiarioOffline.carpetaDePrueba = Directory('${tmpDir.path}/checkin_cola')..createSync(recursive: true);
    ColaPredespachoOffline.carpetaDePrueba = Directory('${tmpDir.path}/predespacho_cola')..createSync(recursive: true);
    ColaEntregasRutaOffline.carpetaDePrueba = Directory('${tmpDir.path}/entregas_ruta_cola')..createSync(recursive: true);
    ColaClientesNuevosOffline.carpetaDePrueba = Directory('${tmpDir.path}/clientes_nuevos_cola')..createSync(recursive: true);
    DescargaSegundoPlano.instancia.modoPrueba = true;

    fotoStub1 = File('${tmpDir.path}/f1.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
    fotoStub2 = File('${tmpDir.path}/f2.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xD9]);

    local = AlmacenEnMemoria();
    RedTelefono.instancia.wifiDePrueba = true;
    RedTelefono.instancia.conectadoDePrueba = true;
  });

  tearDown(() {
    SincronizadorOffline.instancia.reiniciarParaPruebas();
    DescargaSegundoPlano.instancia.reiniciarParaPruebas();
    RedTelefono.instancia.wifiDePrueba = null;
    RedTelefono.instancia.conectadoDePrueba = null;
    RedTelefono.instancia.conectadoActual.value = null;
    CatalogoOffline.olvidarCarpeta();
    CatalogoOffline.carpetaDePrueba = null;
    VisitasOffline.reiniciarParaPruebas();
    ColaPedidosOffline.reiniciarParaPruebas();
    CobrosOffline.reiniciarParaPruebas();
    ConteosOffline.reiniciarParaPruebas();
    ColaCheckinDiarioOffline.reiniciarParaPruebas();
    ColaPredespachoOffline.reiniciarParaPruebas();
    ColaEntregasRutaOffline.reiniciarParaPruebas();
    ColaClientesNuevosOffline.reiniciarParaPruebas();
    try {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('1. Delta Sync del Catálogo: fusiona modificados/nuevos, quita eliminados y limpia fotos huérfanas', () async {
    var llamadasProductos = 0;
    String? ultimoUpdatedSince;
    var faseSync = 1;

    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/catalogo/inicio')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'location_id': 17,
              'price_detal_type': 'pd1',
              'price_mayor_type': 'pm1',
              'label_detal': 'Detal',
              'label_mayor': 'Mayor',
              'ubicaciones': [
                {
                  'id': 17,
                  'nombre': 'GHM OIL GTO',
                  'detal': [
                    {'k': 'pd1', 'label': 'Detal'},
                  ],
                  'mayor': [
                    {'k': 'pm1', 'label': 'Mayor'},
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/catalogo/productos')) {
          if (req.url.queryParameters['modo'] == 'filtros') {
            return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json'});
          }
          llamadasProductos++;
          ultimoUpdatedSince = req.url.queryParameters['updated_since'];
          if (faseSync == 1) {
            return http.Response(
              jsonEncode({
                'data': [
                  {'id': 101, 'product_name': 'ACEITE 20W50', 'sub_sku': 'A20', 'price_detal': 45, 'stock': 10, 'image_url': '/uploads/img/a20.jpg'},
                  {'id': 102, 'product_name': 'FILTRO AIRE', 'sub_sku': 'FA1', 'price_detal': 12, 'stock': 5, 'image_url': '/uploads/img/fa1.jpg'},
                  {'id': 103, 'product_name': 'BUJIA IRIDIUM', 'sub_sku': 'BJ9', 'price_detal': 8, 'stock': 30, 'image_url': ''},
                ],
                'current_page': 1,
                'last_page': 1,
                'total': 3,
                'location_id': 17,
                'servidor_ts': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
                'modo_delta': false,
                'eliminados_ids': [],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          } else {
            return http.Response(
              jsonEncode({
                'data': [
                  // Modificado (nuevo precio y stock)
                  {'id': 101, 'product_name': 'ACEITE 20W50', 'sub_sku': 'A20', 'price_detal': 49, 'stock': 25, 'image_url': '/uploads/img/a20.jpg'},
                  // Producto nuevo
                  {'id': 104, 'product_name': 'BATERIA 800AMP', 'sub_sku': 'BAT800', 'price_detal': 95, 'stock': 4, 'image_url': '/uploads/img/bat800.jpg'},
                ],
                'current_page': 1,
                'last_page': 1,
                'total': 2,
                'location_id': 17,
                'servidor_ts': DateTime.now().toIso8601String(),
                'modo_delta': true,
                'eliminados_ids': [102],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
        }
        if (path.contains('/uploads/img/')) {
          return http.Response.bytes(const [0xFF, 0xD8, 0xFF, 0xD9], 200);
        }
        return http.Response('{}', 404);
      }),
    )..token = 'tok_test';

    // 1ª descarga completa.
    final res1 = await CatalogoOffline.instancia.descargarAlmacen(
      api,
      usuarioId: 35,
      locationId: 17,
      incluirFotos: true,
    );
    expect(res1.totalProductos, 3);
    expect(ultimoUpdatedSince, isNull);
    expect(llamadasProductos, 1);

    // 2ª descarga incremental (Delta Sync).
    faseSync = 2;
    final res2 = await CatalogoOffline.instancia.descargarAlmacen(
      api,
      usuarioId: 35,
      locationId: 17,
      incluirFotos: true,
    );
    expect(ultimoUpdatedSince, isNotNull);
    expect(res2.totalProductos, 3); // 101 (modificado), 103 (intacto), 104 (nuevo); 102 eliminado.

    final almacen = await CatalogoOffline.instancia.leerAlmacen(35, 17);
    expect(almacen, isNotNull);
    final ids = almacen!.productos.map((p) => p['id']).toList();
    expect(ids, containsAll([101, 103, 104]));
    expect(ids, isNot(contains(102)));
    final p101 = almacen.productos.firstWhere((p) => p['id'] == 101);
    expect(p101['price_detal'], 49);
    expect(p101['stock'], 25);

    // La foto de `102` (`fa1.jpg`) quedó huérfana tras eliminar el producto: `limpiarFotosHuerfanas` la libera.
    final desgloseAntes = await CatalogoOffline.instancia.medirDesglose();
    expect(desgloseAntes.archivosFotos, 3);
    final liberados = await CatalogoOffline.instancia.limpiarFotosHuerfanas();
    expect(liberados, greaterThan(0));
    final desgloseDespues = await CatalogoOffline.instancia.medirDesglose();
    expect(desgloseDespues.archivosFotos, 2);
  });

  test('2. Choferes sin señal: ColaEntregasRutaOffline actualiza la ruta en vivo y sube entregas/posposiciones', () async {
    const uid = 42;
    final fFirmada = await ColaEntregasRutaOffline.instancia.copiarFotos(
      uid,
      paradaId: 501,
      prefijo: 'firmada',
      archivos: [fotoStub1],
    );
    final fEntrega = await ColaEntregasRutaOffline.instancia.copiarFotos(
      uid,
      paradaId: 501,
      prefijo: 'entrega',
      archivos: [fotoStub2],
    );
    final fPosponer = await ColaEntregasRutaOffline.instancia.copiarFotos(
      uid,
      paradaId: 502,
      prefijo: 'posponer',
      archivos: [fotoStub1],
    );

    await ColaEntregasRutaOffline.instancia.encolar(
      EntregaRutaPendiente(
        usuarioId: uid,
        rutaId: 88,
        paradaId: 501,
        pedidoId: 9001,
        cliente: 'REPUESTOS EL SOL',
        documento: 'Factura 134001',
        accion: 'entregar',
        notas: 'Recibió encargado',
        fotoFirmada: fFirmada.first,
        fotos: fEntrega,
        horaHecho: '2:15 p. m.',
        creadoEnIso: '2026-12-22T14:15:00',
        timestampMs: 1000,
      ),
      local: local,
    );

    await ColaEntregasRutaOffline.instancia.encolar(
      EntregaRutaPendiente(
        usuarioId: uid,
        rutaId: 88,
        paradaId: 502,
        pedidoId: 9002,
        cliente: 'LUBRICANTES ORIENTE',
        documento: 'Factura 134002',
        accion: 'posponer',
        motivoTipo: 'cerrado',
        notas: 'Santamaría abajo',
        fotos: fPosponer,
        horaHecho: '2:40 p. m.',
        creadoEnIso: '2026-12-22T14:40:00',
        timestampMs: 2000,
      ),
      local: local,
    );

    final rutaRemota = <String, dynamic>{
      'id': 88,
      'estado': 'en_curso',
      'mia': true,
      'lista': [
        {'id': 501, 'pedido': 9001, 'cliente': 'REPUESTOS EL SOL', 'estado': 'pendiente'},
        {'id': 502, 'pedido': 9002, 'cliente': 'LUBRICANTES ORIENTE', 'estado': 'pendiente'},
        {'id': 503, 'pedido': 9003, 'cliente': 'AUTO PARTES SUR', 'estado': 'pendiente'},
      ],
    };

    final rutaConCola = ColaEntregasRutaOffline.instancia.aplicarSobreRuta(uid, rutaRemota);
    final paradas = (rutaConCola['lista'] as List).cast<Map<String, dynamic>>();
    expect(paradas[0]['estado'], 'entregada');
    expect(paradas[0]['_cola_offline'], isTrue);
    expect(paradas[1]['estado'], 'pospuesta');
    expect(paradas[2]['estado'], 'pendiente');

    final rutasGolpeadas = <String>[];
    final api = Api(
      cliente: MockClient((req) async {
        rutasGolpeadas.add(req.url.path);
        return http.Response(jsonEncode({'success': 1, 'msg': 'OK'}), 200, headers: {'content-type': 'application/json'});
      }),
    )..token = 'tok_chofer';

    final subidos = await ColaEntregasRutaOffline.instancia.sincronizar(api, uid, local: local);
    expect(subidos, 2);
    expect(ColaEntregasRutaOffline.instancia.pendientesDe(uid), isEmpty);
    expect(rutasGolpeadas.length, 2);
    expect(rutasGolpeadas[0], endsWith('/mi-panel/proceso/9001/entregar'));
    expect(rutasGolpeadas[1], endsWith('/mi-panel/rutas/paradas/502/posponer'));
  });

  test('3. Cadena offline Nuevo cliente -> Pedido POS -> Visita: crea cliente primero y propaga su ID real', () async {
    const uid = 55;
    final idTemp = ClienteNuevoPendiente.generarIdTemporal();
    expect(idTemp, lessThan(0));

    final nuevoCli = ClienteNuevoPendiente(
      usuarioId: uid,
      idTemporal: idTemp,
      claveEnvio: 'uuid-cli-1',
      locationId: 17,
      locationNombre: 'TECNO GHM GTO',
      nombre: 'INVERSIONES NUEVA RUTA',
      cedula: 'J-50123456-7',
      telefono: '04141234567',
      direccion: 'Av. Bolívar local 4',
      creadoEnIso: '2026-12-22T10:00:00',
      timestampMs: 1000,
    );
    await ColaClientesNuevosOffline.instancia.encolar(nuevoCli, local: local);

    // Verifica que la evaluación offline funciona para `idTemp < 0`.
    final eval = await VisitasOffline.instancia.obtenerDatosEvaluacion(
      uid,
      idTemp,
      clienteRespaldo: nuevoCli.comoFilaCartera(),
    );
    expect(eval, isNotNull);
    expect((eval!['cliente'] as Map)['id'], idTemp);

    // Encolamos un pedido POS apuntando al `idTemp` negativo.
    await ColaPedidosOffline.instancia.encolar(
      PedidoPendiente(
        claveEnvio: 'uuid-ped-1',
        usuarioId: uid,
        tipo: 'pedido',
        ubicacionId: 17,
        ubicacionNombre: 'TECNO GHM GTO',
        clienteId: idTemp,
        clienteNombre: nuevoCli.nombreCompleto,
        conv: 0,
        unidades: 4,
        totalEstimado: 180.0,
        costoEstimado: 0,
        condicion: 'contado',
        moneda: 'divisa',
        creadoEn: '2026-12-22 10:05:00',
        timestampMs: 1500,
        payload: {
          'tipo': 'pedido',
          'location_id': 17,
          'contact_id': idTemp,
          'clave_envio': 'uuid-ped-1',
          'lineas': [
            {'variation_id': 101, 'cantidad': 4},
          ],
        },
      ),
      local: local,
    );

    // Encolamos la visita apuntando también a `idTemp`.
    await ColaVisitasOffline.instancia.encolar(
      usuarioId: uid,
      clienteId: idTemp,
      clienteNombre: nuevoCli.nombreCompleto,
      paradaId: 0,
      rutaId: 0,
      conv: 0,
      tipo: 'evaluacion',
      resultado: 'otro',
      nota: 'Primer pedido cerrado en frío',
      fechaVisita: '2026-12-22 10:08:00',
      timestampMs: 2000,
      campos: {'tipo': 'evaluacion', 'resultado': 'otro'},
      fotos: [fotoStub1],
      local: local,
    );

    // Verifica la Bandeja Central antes de subir.
    final resumenAntes = GestorColasOffline.instancia.resumenMemoria(uid);
    expect(resumenAntes.total, 3);

    final ordenLlamadas = <String>[];
    int? contactIdRecibidoEnPos;

    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/rutas/chat/cliente-nuevo')) {
          ordenLlamadas.add('cliente-nuevo');
          return http.Response(
            jsonEncode({
              'success': true,
              'msg': 'Cliente registrado.',
              'cliente': {
                'id': 9876,
                'nombre': 'INVERSIONES NUEVA RUTA',
                'telefono': '04141234567',
                'cedula': 'J-50123456-7',
                'direccion': 'Av. Bolívar local 4',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/pos/guardar')) {
          ordenLlamadas.add('pos-guardar');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          contactIdRecibidoEnPos = body['contact_id'] as int?;
          return http.Response(jsonEncode({'success': true, 'msg': 'Pedido creado'}), 200, headers: {'content-type': 'application/json'});
        }
        if (path.endsWith('/rutas/evaluar/9876')) {
          ordenLlamadas.add('visita-9876');
          return http.Response(jsonEncode({'success': 1, 'msg': 'Visita guardada'}), 200, headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'message': 'Ruta inesperada: $path'}), 404);
      }),
    )..token = 'tok_vendedor';

    final sincronizados = await GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local);
    expect(sincronizados, 3);
    expect(ordenLlamadas, ['cliente-nuevo', 'pos-guardar', 'visita-9876']);
    expect(contactIdRecibidoEnPos, 9876);
    expect(GestorColasOffline.instancia.resumenMemoria(uid).total, 0);
  });

  test('4. Jitter escalonado por usuario (0-12 min) y push FCM silencioso sync_offline_turno en Wi-Fi', () async {
    final base = DateTime(2026, 12, 22, 0, 30, 0);
    // Sin usuario (0) mantiene 01:00:02 exacto.
    final sinUid = SincronizadorOffline.proximoHorarioAutomatico(base);
    expect(sinUid.hour, 1);
    expect(sinUid.minute, 0);
    expect(sinUid.second, 2);

    // Con distintos usuarios reparte los minutos entre 0 y 12 de forma determinista.
    final minutosVistos = <int>{};
    for (var u = 1; u <= 20; u++) {
      final d = SincronizadorOffline.desfaseMinutosDeUsuario(u);
      expect(d, inInclusiveRange(0, 12));
      minutosVistos.add(d);
      final prox = SincronizadorOffline.proximoHorarioAutomatico(base, usuarioId: u);
      expect(prox.hour, 1);
      expect(prox.minute, d);
    }
    expect(minutosVistos.length, greaterThan(8));

    // Push FCM silencioso `sync_offline_turno`: no corre en datos móviles, sí refresca caché en Wi-Fi.
    await local.guardar(
      'arranque',
      jsonEncode({
        'usuario': {'id': 77, 'username': 'op', 'nombre': 'Operador'},
        'perfil': {'rol': 'Vendedor'},
        'permisos': {'admin': false},
        'servidor': {'ahora': '2026-12-22T01:05:00-04:00'},
      }),
    );

    var peticionesPush = 0;
    final apiPush = Api(
      cliente: MockClient((req) async {
        peticionesPush++;
        if (req.url.path.endsWith('/mi-panel/rutas/mias')) {
          return http.Response(
            jsonEncode({
              'success': 1,
              'rutas': [
                {'id': 321, 'estado': 'en_curso'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(jsonEncode({'success': 1, 'ok': true}), 200, headers: {'content-type': 'application/json'});
      }),
    )..token = 'tok_bg';

    final okMovil = await BandejaAvisos.sincronizarTurnoSilencioso(
      const {'tipo': 'sync_offline_turno', 'turno': '2026-12-22_01'},
      apiPrueba: apiPush,
      localPrueba: local,
      enWifiPrueba: false,
    );
    expect(okMovil, isFalse);
    expect(peticionesPush, 0);

    final okWifi = await BandejaAvisos.sincronizarTurnoSilencioso(
      const {'tipo': 'sync_offline_turno', 'turno': '2026-12-22_01'},
      apiPrueba: apiPush,
      localPrueba: local,
      enWifiPrueba: true,
    );
    expect(okWifi, isTrue);
    expect(peticionesPush, greaterThanOrEqualTo(6));
    expect(await apiPush.tieneCache('/mi-panel/rutas/321'), isTrue);
    expect(await local.leer('u77_off_sync_push_turno'), '2026-12-22_01');
  });

  test('5. Compresor preventivo de fotos offline: reduce imágenes grandes >380 KB a <=1600 px y respeta pequeñas/PDF', () async {
    // 1. Archivo pequeño (< 380 KB) se copia intacto sin decodificar.
    final destPeq = File('${tmpDir.path}/copia_peq.jpg');
    await copiarFotoOptimizada(fotoStub1, destPeq.path);
    expect(await destPeq.readAsBytes(), const [0xFF, 0xD8, 0xFF, 0xD9]);

    // 2. Imagen grande tipo foto de cámara (2200x1650 en BMP > 10 MB) se redimensiona a <=1600 px y baja a ~150-240 KB.
    final lienzo = img.Image(width: 2200, height: 1650);
    for (var y = 0; y < 1650; y++) {
      final g = (y * 255) ~/ 1650;
      for (var x = 0; x < 2200; x++) {
        final r = (x * 255) ~/ 2200;
        final b = ((x + y) * 255) ~/ 3850;
        lienzo.setPixelRgb(x, y, r, g, b);
      }
    }
    final origenGrande = File('${tmpDir.path}/foto_camara_grande.bmp')
      ..writeAsBytesSync(img.encodeBmp(lienzo));
    final tamOriginal = await origenGrande.length();
    expect(tamOriginal, greaterThan(380 * 1024));

    final destOpt = File('${tmpDir.path}/foto_optimizada.jpg');
    await copiarFotoOptimizada(origenGrande, destOpt.path);
    final tamFinal = await destOpt.length();
    expect(tamFinal, lessThan(300 * 1024));
    expect(tamFinal, lessThan(tamOriginal ~/ 20));

    final decFinal = img.decodeImage(await destOpt.readAsBytes());
    expect(decFinal, isNotNull);
    expect(decFinal!.width, 1600);
    expect(decFinal.height, 1200);
  });

  test('6. Ráfaga de señal (false -> true): ChatsEstado vacía todas las colas en < 0.4 s sin esperar al reloj de sondeo', () async {
    const uid = 61;
    RedTelefono.instancia.conectadoActual.value = false;

    await ColaPedidosOffline.instancia.encolar(
      PedidoPendiente(
        claveEnvio: 'uuid-rafaga-1',
        usuarioId: uid,
        tipo: 'pedido',
        ubicacionId: 17,
        ubicacionNombre: 'GHM OIL GTO',
        clienteId: 500,
        clienteNombre: 'AUTO REPUESTOS NORTE',
        conv: 0,
        unidades: 2,
        totalEstimado: 90,
        costoEstimado: 0,
        condicion: 'contado',
        moneda: 'divisa',
        creadoEn: '2026-12-22 15:00:00',
        timestampMs: 1000,
        payload: {
          'tipo': 'pedido',
          'location_id': 17,
          'contact_id': 500,
          'clave_envio': 'uuid-rafaga-1',
          'lineas': [
            {'variation_id': 101, 'cantidad': 2},
          ],
        },
      ),
      local: local,
    );

    var subidosServidor = 0;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/pos/guardar')) {
          subidosServidor++;
          return http.Response(jsonEncode({'success': true, 'msg': 'OK'}), 200, headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true, 'sin_cambios': true}), 200, headers: {'content-type': 'application/json'});
      }),
    )..token = 'tok_rafaga';

    final chats = ChatsEstado(
      api,
      observarCicloDeVida: false,
      escucharRed: true,
      local: local,
      miId: uid,
    );
    addTearDown(chats.dispose);

    expect(subidosServidor, 0);
    // Simula ráfaga de señal detectada por ConnectivityManager.
    RedTelefono.instancia.conectadoActual.value = true;
    await Future<void>.delayed(const Duration(milliseconds: 380));

    expect(subidosServidor, 1);
    expect(ColaPedidosOffline.instancia.pendientesDe(uid), isEmpty);
  });

  test('7. Descuento en vivo de ColaCobrosOffline: resta abonos en cola de facturas y deuda en Cobros y Ficha Cliente', () async {
    const uid = 62;
    await CobrosOffline.instancia.guardarInicioSuelto(uid, {
      'ok': true,
      'tasas': {'bcv': 52.5, 'usdt': 55.0},
      'recientes': [
        {
          'id': 801,
          'nombre': 'DISTRIBUIDORA LA COSTA',
          'rif': 'J-30111222-3',
          'telefono': '04125550101',
          'deuda': 300.0,
          'en_revision': 0.0,
        },
      ],
    });
    await CobrosOffline.instancia.guardarClienteSuelto(uid, 801, {
      'ok': true,
      'nombre': 'DISTRIBUIDORA LA COSTA',
      'rif': 'J-30111222-3',
      'deuda': 300.0,
      'en_revision': 0.0,
      'vendedor': 'Carlos',
      'facturas': [
        {'id': 11, 'numero': 'F-100', 'fecha': '2026-12-01', 'vence': '2026-12-10', 'dias_mora': 12, 'total': 100.0, 'pagado': 0.0, 'disponible': 100.0},
        {'id': 12, 'numero': 'F-200', 'fecha': '2026-12-05', 'vence': '2026-12-15', 'dias_mora': 7, 'total': 200.0, 'pagado': 0.0, 'disponible': 200.0},
      ],
    });

    // El vendedor registra un cobro sin conexión que salda F-100 ($100) y abona $80 a F-200.
    await ColaCobrosOffline.instancia.encolar(
      CobroPendiente(
        usuarioId: uid,
        claveUuid: 'cob-uuid-1',
        conv: 0,
        timestampMs: 1000,
        creadoEnIso: '2026-12-22T15:10:00',
        clienteNombre: 'DISTRIBUIDORA LA COSTA',
        clientes: const [(id: 801, nombre: 'DISTRIBUIDORA LA COSTA')],
        totalUsd: 180.0,
        metodo: 'transferencia',
        fecha: '2026-12-22',
        facturasResumen: 'F-100, F-200',
        campos: {
          'contact_id': '801',
          'reparto': jsonEncode([
            {'numero': 'F-100', 'monto': 100.0},
            {'numero': 'F-200', 'monto': 80.0},
          ]),
        },
        fotosLocales: [fotoStub1.path],
      ),
      local: local,
    );

    final detCobro = await CobrosOffline.instancia.armarClienteLocal(
      uid,
      const [(id: 801, nombre: 'DISTRIBUIDORA LA COSTA')],
      '2026-12-22',
    );
    expect(detCobro, isNotNull);
    final facs = (detCobro!['facturas'] as List).cast<Map<String, dynamic>>();
    // F-100 quedó 100 % cubierta y ya no se ofrece para doble cobro; F-200 baja a $120 disponibles.
    expect(facs.length, 1);
    expect(facs.first['numero'], 'F-200');
    expect(facs.first['disponible'], 120.0);
    expect(facs.first['abono_cola_offline'], 80.0);
    expect(detCobro['deuda'], 120.0);
    expect(detCobro['en_revision'], 180.0);

    final listaCli = await CobrosOffline.instancia.buscarClientesLocal(uid, 'COSTA', incluirRespaldoVisitas: false);
    expect(listaCli.single['deuda'], 120.0);
    expect(listaCli.single['en_revision'], 180.0);

    final fichaVis = await VisitasOffline.instancia.sintetizarFichaCliente(uid, 801);
    expect(fichaVis, isNotNull);
    expect(fichaVis!['deuda'], 120.0);
    expect((fichaVis['facturas'] as List).length, 1);
  });

  test('8. Reserva inmediata de stock desde ColaPedidosOffline: descuenta pedidos en cola pero ignora cotizaciones', () async {
    const uid = 63;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/catalogo/inicio')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'location_id': 17,
              'price_detal_type': 'pd1',
              'price_mayor_type': 'pm1',
              'ubicaciones': [
                {'id': 17, 'nombre': 'GHM OIL GTO'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.url.path.endsWith('/catalogo/productos')) {
          if (req.url.queryParameters['modo'] == 'filtros') {
            return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json'});
          }
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 301, 'product_id': 90, 'product_name': 'BATERIA TITAN 700', 'sub_sku': 'BAT-700', 'type': 'single', 'price_detal': 95, 'stock': 4},
              ],
              'current_page': 1,
              'last_page': 1,
              'total': 1,
              'location_id': 17,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..token = 'tok_stock';

    await CatalogoOffline.instancia.descargarAlmacen(api, usuarioId: uid, locationId: 17, incluirFotos: false);

    // 1. Una cotización NO aparta inventario.
    await ColaPedidosOffline.instancia.encolar(
      PedidoPendiente(
        claveEnvio: 'cot-no-stock',
        usuarioId: uid,
        tipo: 'cotizacion',
        ubicacionId: 17,
        ubicacionNombre: 'GHM OIL GTO',
        clienteId: 10,
        clienteNombre: 'Cliente A',
        conv: 0,
        unidades: 3,
        totalEstimado: 285,
        costoEstimado: 0,
        condicion: 'contado',
        moneda: 'divisa',
        creadoEn: '2026-12-22 15:20:00',
        timestampMs: 1000,
        payload: {
          'lineas': [
            {'variation_id': 301, 'cantidad': 3},
          ],
        },
      ),
      local: local,
    );
    var resPos = await PosOffline.consultarProductosPos(usuarioId: uid, ubicacion: 17, termino: 'TITAN');
    expect(resPos!.productos.single.stock, 4.0);
    expect(resPos.productos.single.soloCotizar, isFalse);

    // 2. Un pedido firme de 4 unidades agota el stock restante en vivo y activa `soloCotizar`.
    await ColaPedidosOffline.instancia.encolar(
      PedidoPendiente(
        claveEnvio: 'ped-reserva-4',
        usuarioId: uid,
        tipo: 'pedido',
        ubicacionId: 17,
        ubicacionNombre: 'GHM OIL GTO',
        clienteId: 11,
        clienteNombre: 'Cliente B',
        conv: 0,
        unidades: 4,
        totalEstimado: 380,
        costoEstimado: 0,
        condicion: 'contado',
        moneda: 'divisa',
        creadoEn: '2026-12-22 15:22:00',
        timestampMs: 2000,
        payload: {
          'lineas': [
            {'variation_id': 301, 'cantidad': 4},
          ],
        },
      ),
      local: local,
    );

    resPos = await PosOffline.consultarProductosPos(usuarioId: uid, ubicacion: 17, termino: 'TITAN');
    expect(resPos!.productos.single.stock, 0.0);
    expect(resPos.productos.single.stockTexto, '0 (4 en cola)');
    expect(resPos.productos.single.soloCotizar, isTrue);
  });

  test('9. PdfComprobanteOffline: genera PDFs 1.4 válidos para Pedidos/Cotizaciones y Cobros sin señal', () async {
    const uid = 64;
    final ped = PedidoPendiente(
      claveEnvio: 'ab12cd34-ef56',
      usuarioId: uid,
      tipo: 'cotizacion',
      ubicacionId: 17,
      ubicacionNombre: 'GHM OIL GTO',
      clienteId: 700,
      clienteNombre: 'SERVICIOS AUTOMOTRICES ORINOCO',
      conv: 0,
      unidades: 6,
      totalEstimado: 270.0,
      costoEstimado: 0,
      condicion: 'credito',
      moneda: 'divisa',
      creadoEn: '2026-12-22 15:30:00',
      timestampMs: 1000,
      payload: {
        'dias': 15,
        'nota': 'Entrega urgente por mostrador',
        'lineas': [
          {'variation_id': 101, 'cantidad': 6},
        ],
      },
      lineasResumen: const [
        {
          'variation_id': 101,
          'nombre': 'ACEITE MINERAL 20W50 CAJA 12L',
          'sku': 'GHM-20W50',
          'unidad': 'Caja',
          'cantidad': 6,
          'precio_unit': 45.0,
          'subtotal': 270.0,
        },
      ],
    );
    await ColaPedidosOffline.instancia.encolar(ped, local: local);

    final pdfPed = PdfComprobanteOffline.generarDePedido(ped);
    final txtPed = latin1.decode(pdfPed, allowInvalid: true);
    expect(txtPed.startsWith('%PDF-1.4'), isTrue);
    expect(txtPed.trimRight().endsWith('%%EOF'), isTrue);
    expect(txtPed, contains('SERVICIOS AUTOMOTRICES ORINOCO'));
    expect(txtPed, contains('ACEITE MINERAL 20W50 CAJA 12L'));
    expect(txtPed, contains('COT-AB12CD34'));

    final cob = CobroPendiente(
      usuarioId: uid,
      claveUuid: '99887766-aabb',
      conv: 0,
      timestampMs: 2000,
      creadoEnIso: '2026-12-22T15:35:00',
      clienteNombre: 'SERVICIOS AUTOMOTRICES ORINOCO',
      clientes: const [(id: 700, nombre: 'SERVICIOS AUTOMOTRICES ORINOCO')],
      totalUsd: 150.0,
      metodo: 'transferencia',
      fecha: '2026-12-22',
      facturasResumen: 'F-9001',
      campos: {
        'banco': 'Banesco',
        'ref': '00445566',
        'monto': '7875',
        'tasa': '52.5',
        'tasa_tipo': 'bcv',
        'reparto': jsonEncode([
          {'numero': 'F-9001', 'monto': 150.0},
        ]),
      },
      fotosLocales: [fotoStub1.path],
    );
    await ColaCobrosOffline.instancia.encolar(cob, local: local);

    final pdfCob = PdfComprobanteOffline.generarDeCobro(cob);
    final txtCob = latin1.decode(pdfCob, allowInvalid: true);
    expect(txtCob.startsWith('%PDF-1.4'), isTrue);
    expect(txtCob.trimRight().endsWith('%%EOF'), isTrue);
    expect(txtCob, contains('RECIBO PROVISIONAL DE COBRO'));
    expect(txtCob, contains('Factura F-9001'));
    expect(txtCob, contains('Banesco'));

    final bandeja = await GestorColasOffline.instancia.listarTodo(uid, local: local);
    expect(bandeja.length, 2);
    expect(bandeja.every((x) => x.compartirPdf != null), isTrue);
  });

  test('10. Progreso estrictamente creciente (sin rebotar 71% -> 70%) en almacenes paralelos y en actualización de APK', () async {
    // Parte A: 4 almacenes descargándose de 2 en 2 en paralelo con múltiples páginas, filtros y listas de precios extra.
    final apiCat = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/catalogo/inicio')) {
          final lid = int.tryParse(req.url.queryParameters['location_id'] ?? '1') ?? 1;
          await Future<void>.delayed(Duration(milliseconds: lid.isEven ? 5 : 15));
          return http.Response(
            jsonEncode({
              'success': true,
              'location_id': lid,
              'price_detal_type': 'pd1',
              'price_mayor_type': 'pm1',
              'ubicaciones': [
                {
                  'id': lid,
                  'nombre': 'Sede #$lid',
                  'detal': [
                    {'k': 'pd1', 'label': 'Detal 1'},
                    {'k': 'pd2', 'label': 'Detal 2'},
                  ],
                  'mayor': [
                    {'k': 'pm1', 'label': 'Mayor 1'},
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/catalogo/productos')) {
          if (req.url.queryParameters['modo'] == 'filtros') {
            await Future<void>.delayed(const Duration(milliseconds: 8));
            return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json'});
          }
          final page = int.tryParse(req.url.queryParameters['page'] ?? '1') ?? 1;
          await Future<void>.delayed(Duration(milliseconds: page == 1 ? 6 : 12));
          return http.Response(
            jsonEncode({
              'data': [
                {'id': page * 10 + 1, 'product_name': 'PROD $page', 'sub_sku': 'S-$page', 'price_detal': 10, 'stock': 5},
              ],
              'current_page': page,
              'last_page': 2,
              'total': 2,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    )..token = 'tok_prog';

    final barrasCat = <double>[];
    final pctsCat = <int>[];
    await CatalogoOffline.instancia.descargarTodos(
      apiCat,
      usuarioId: 91,
      locationIds: const [1, 2, 3, 4],
      incluirFotos: false,
      maxAlmacenesConcurrentes: 2,
      alProgreso: (p) {
        barrasCat.add(p.progresoBarra);
        pctsCat.add((p.progresoBarra * 100).floor());
      },
    );

    expect(barrasCat.length, greaterThan(12));
    for (var i = 1; i < barrasCat.length; i++) {
      expect(
        barrasCat[i],
        greaterThanOrEqualTo(barrasCat[i - 1]),
        reason: 'El progreso de almacenes paralelos retrocedió en el evento $i: ${barrasCat[i - 1]} -> ${barrasCat[i]}',
      );
      expect(pctsCat[i], greaterThanOrEqualTo(pctsCat[i - 1]));
    }
    expect(pctsCat.last, 100);

    // Parte B: Descarga de actualización APK con corte a mitad (71 %) y reintento automático.
    const totalBytes = 10000;
    var intentosApk = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('ghm.chat/instalar'),
      (call) async {
        if (call.method == 'abi') return 'arm64-v8a';
        if (call.method == 'puede') return true;
        return null;
      },
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('open_filex'),
      (call) async => jsonEncode({'type': 0, 'message': 'done'}),
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('ghm.chat/instalar'), null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('open_filex'), null);
    });

    final apiApk = Api(
      cliente: MockClient.streaming((req, _) async {
        intentosApk++;
        final ctrl = StreamController<List<int>>();
        if (intentosApk == 1) {
          // Llega al 71 % (7100 de 10000 bytes) y falla la red; incluso si el servidor en el intento 2 responde 200
          // desde cero en vez de 206, el porcentaje mostrado al usuario nunca debe bajar de 71 % a 70 %.
          Future<void>(() async {
            ctrl.add(List<int>.filled(7000, 1));
            await Future<void>.delayed(const Duration(milliseconds: 5));
            ctrl.add(List<int>.filled(100, 1));
            await Future<void>.delayed(const Duration(milliseconds: 5));
            ctrl.addError(const SocketException('Corte de señal'));
            await ctrl.close();
          });
          return http.StreamedResponse(ctrl.stream, 200, contentLength: totalBytes);
        } else {
          Future<void>(() async {
            for (var k = 0; k < 10; k++) {
              ctrl.add(List<int>.filled(1000, 2));
              await Future<void>.delayed(const Duration(milliseconds: 2));
            }
            await ctrl.close();
          });
          return http.StreamedResponse(ctrl.stream, 200, contentLength: totalBytes);
        }
      }),
    )..token = 'tok_apk';

    // Inyectamos `path_provider` temporal para `Actualizador._archivo`.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmpDir.path,
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    });

    final actualizador = Actualizador(apiApk, local: local);
    final pctsApk = <int>[];
    final errApk = await actualizador.instalar(
      VersionPublicada(
        version: '9.9.9',
        build: 9999,
        notas: 'Prueba',
        obligatoria: false,
        tamanio: totalBytes,
      ),
      espera: const Duration(milliseconds: 10),
      alProgreso: (p) => pctsApk.add((p * 100).floor()),
    );
    expect(errApk, isNull);
    expect(intentosApk, 2);
    expect(pctsApk, contains(71));
    for (var i = 1; i < pctsApk.length; i++) {
      expect(
        pctsApk[i],
        greaterThanOrEqualTo(pctsApk[i - 1]),
        reason: 'El porcentaje de actualización APK bajó de ${pctsApk[i - 1]}% a ${pctsApk[i]}%',
      );
    }
    expect(pctsApk.last, 100);
  });
}
