import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/agenda_offline.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/bandeja_avisos.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/api/catalogo_offline.dart';
import 'package:chat_ghm/api/clientes_nuevos_offline.dart';
import 'package:chat_ghm/api/conteos_offline.dart';
import 'package:chat_ghm/api/descarga_segundo_plano.dart';
import 'package:chat_ghm/api/ficha_credito_offline.dart';
import 'package:chat_ghm/api/gestor_colas_offline.dart';
import 'package:chat_ghm/api/pdf_ficha_credito.dart';
import 'package:chat_ghm/api/red_telefono.dart';
import 'package:chat_ghm/api/revision_gratis_offline.dart';
import 'package:chat_ghm/api/visitas_offline.dart';
import 'package:chat_ghm/asistencia/cola_asistencia.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/mi_aviso_estado.dart';
import 'package:chat_ghm/estado/revision_gratis_estado.dart';
import 'package:chat_ghm/pantallas/revision_gratis.dart';
import 'package:chat_ghm/pantallas/solicitudes_deuda.dart';
import 'package:chat_ghm/pantallas/traslados_panel.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

final _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
);

void main() {
  late Directory tmpRaiz;

  setUp(() {
    tmpRaiz = Directory.systemTemp.createTempSync('ghm_off_1006_');
    VisitasOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/visitas')..createSync(recursive: true);
    ColaClientesNuevosOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/clientes_nuevos')..createSync(recursive: true);
    ColaFichaCreditoOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/fichas_credito')..createSync(recursive: true);
    RevisionGratisOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/revision_gratis')..createSync(recursive: true);
    ConteosOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/conteos')..createSync(recursive: true);
    AgendaOffline.carpetaDePrueba = Directory('${tmpRaiz.path}/agenda')..createSync(recursive: true);
    Borrador.carpetaDePrueba = Directory('${tmpRaiz.path}/borradores')..createSync(recursive: true);
    ColaEnvio.carpetaDePrueba = Directory('${tmpRaiz.path}/cola_envio')..createSync(recursive: true);

    DescargaSegundoPlano.instancia.reiniciarParaPruebas();
    DescargaSegundoPlano.instancia.modoPrueba = true;
    RedTelefono.instancia.conectadoDePrueba = null;
    RedTelefono.instancia.wifiDePrueba = null;
    RedTelefono.instancia.conectadoActual.value = null;
    RedTelefono.instancia.ultimaReconexion = null;

    ColaAsistencia.reiniciarMemoriaParaPruebas();
    MiAvisoEstado.reiniciarMemoriaParaPruebas();
    GestorColasOffline.instancia.reiniciarParaPruebas();
  });

  tearDown(() {
    ColaClientesNuevosOffline.reiniciarParaPruebas();
    ColaFichaCreditoOffline.reiniciarParaPruebas();
    RevisionGratisOffline.reiniciarParaPruebas();
    ConteosOffline.reiniciarParaPruebas();
    AgendaOffline.reiniciarParaPruebas();
    ColaAsistencia.reiniciarMemoriaParaPruebas();
    MiAvisoEstado.reiniciarMemoriaParaPruebas();
    ColaEnvio.olvidarCarpeta();
    ColaEnvio.carpetaDePrueba = null;
    VisitasOffline.carpetaDePrueba = null;
    Borrador.carpetaDePrueba = null;
    DescargaSegundoPlano.instancia.reiniciarParaPruebas();
    RedTelefono.instancia.conectadoDePrueba = null;
    RedTelefono.instancia.wifiDePrueba = null;
    RedTelefono.instancia.conectadoActual.value = null;
    RedTelefono.instancia.ultimaReconexion = null;
    GestorColasOffline.instancia.reiniciarParaPruebas();
    try {
      if (tmpRaiz.existsSync()) tmpRaiz.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Bloque A · Anti-señal fantasma y pintado 0 ms desde caché', () {
    test('Api.get limita espera a 5 s cuando ya existe caché, mantiene sinRedReciente y limpia al reconectar', () async {
      final local = AlmacenEnMemoria();
      var modoColgado = false;
      final api = Api(
        cliente: MockClient((r) async {
          if (modoColgado) {
            await Future<void>.delayed(const Duration(seconds: 12));
            return respuestaJson({'ok': true, 'fuente': 'tardia'});
          }
          return respuestaJson({'ok': true, 'fuente': 'viva', 'pendientes': 4});
        }),
      )
        ..token = 'tok-a'
        ..cacheOffline = CacheOffline(local, usuarioId: () => 45);

      // 1. Primera carga en vivo guarda en CacheOffline.
      final viva = await api.get('/solicitudes-deuda/datos', query: const {'estado': 'todos'});
      expect(viva['fuente'], 'viva');
      expect(api.sinRedReciente, isFalse);

      // 2. Señal fantasma (el servidor tarda 12 s, pero al haber caché corta a ~5 s y sirve caché offline).
      modoColgado = true;
      final sw = Stopwatch()..start();
      final desdeCache = await api.get('/solicitudes-deuda/datos', query: const {'estado': 'todos'});
      sw.stop();

      expect(desdeCache['_offline'], isTrue);
      expect(desdeCache['pendientes'], 4);
      expect(sw.elapsedMilliseconds, lessThan(6500));
      expect(api.sinRedReciente, isTrue);

      // 3. Cuando Android confirma transición false -> true, sinRedReciente se limpia al instante.
      RedTelefono.instancia.conectadoActual.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      RedTelefono.instancia.conectadoActual.value = true;
      expect(api.sinRedReciente, isFalse);

      // 4. También se limpia al recibir cualquier respuesta válida del servidor.
      modoColgado = true;
      await api.get('/solicitudes-deuda/datos', query: const {'estado': 'todos'});
      expect(api.sinRedReciente, isTrue);

      modoColgado = false;
      final recuperada = await api.get('/olvido-marca/datos');
      expect(recuperada['ok'], isTrue);
      expect(api.sinRedReciente, isFalse);
    });

    testWidgets('SolicitudesDeudaPantalla y TrasladosPanelPantalla pintan caché en 0 ms con BannerDatosOffline',
        (tester) async {
      final local = AlmacenEnMemoria();
      final cache = CacheOffline(local, usuarioId: () => 35);
      await cache.guardar('/solicitudes-deuda/datos', const {'estado': 'todos'}, {
        'ok': true,
        'puede_aprobar': true,
        've_todas': true,
        'tasa_bcv': 95.5,
        'tipos_deuda': const [],
        'colaboradores_elegibles': const [],
        'sedes': const ['GHM OIL'],
        'kpis': {'pendientes': 2, 'monto_pendiente_usd': 80, 'aprobadas_mes': 1, 'monto_aprobado_mes_usd': 40, 'rechazadas': 0, 'total_visibles': 3},
        'solicitudes': const [
          {'id': 11, 'folio': 'SD-0011', 'colaborador_nombre': 'Pedro Taller', 'monto_usd': 80, 'estado': 'pendiente', 'motivo': 'Herramienta extraviada'},
        ],
      });
      await cache.guardar('/mi-panel/traslados/inicio', const {'vista': 'por_hacer', 'periodo': '30d'}, {
        'ok': true,
        'vista': 'por_hacer',
        'ubicaciones': const [],
        'periodos': const [
          {'clave': '30d', 'nombre': 'Últimos 30 días'},
        ],
        'vistas': const [
          {'clave': 'por_hacer', 'nombre': 'Por hacer', 'total': 1},
        ],
        'conteos': {'por_hacer': 1},
        'items': const [
          {
            'id': 501,
            'folio': 'TR-2026/0501',
            'estado': 'verificacion',
            'estado_label': 'Por verificar',
            'paso': 3,
            'origen': {'nombre': 'ALMACEN CENTRAL'},
            'destino': {'nombre': 'TIENDA CENTRO'},
            'total': 120.0,
            'lineas_count': 2,
          },
        ],
      });

      RedTelefono.instancia.conectadoDePrueba = false;
      final api = Api(
        cliente: MockClient((_) async => throw const SocketException('sin red')),
      )
        ..token = 'tok-cache'
        ..cacheOffline = cache;

      await tester.pumpWidget(MaterialApp(home: SolicitudesDeudaPantalla(api: api)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Pedro Taller'), findsOneWidget);
      expect(find.byType(BannerDatosOffline), findsOneWidget);

      await tester.pumpWidget(MaterialApp(home: TrasladosPanelPantalla(api: api)));
      await tester.pumpAndSettle();

      expect(find.textContaining('TR-2026/0501'), findsOneWidget);
      expect(find.byType(BannerDatosOffline), findsOneWidget);
    });
  });

  group('Bloque B · Cliente nuevo offline -> Ficha de crédito offline + PDF A4 -> Sync en cascada', () {
    test('encola cliente temporal (-501) y su ficha de crédito, exporta PDF A4 offline y propaga idReal=910 al sincronizar',
        () async {
      final local = AlmacenEnMemoria();
      const uid = 35;

      // 1. Vendedor registra un cliente nuevo sin señal (idTemporal = -501).
      final cliPend = ClienteNuevoPendiente(
        idTemporal: -501,
        usuarioId: uid,
        locationId: 17,
        locationNombre: 'TECNO GHM',
        nombre: 'Autorepuestos',
        apellido: 'Los Andes',
        cedula: 'J-50123456-7',
        telefono: '0414-7778899',
        direccion: 'Av. Las Américas, Mérida',
        correo: 'andes@correo.com',
        claveEnvio: 'cli-uuid-501',
        creadoEnIso: '2026-12-30T09:00:00',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
      await ColaClientesNuevosOffline.instancia.encolar(cliPend, local: local);

      // 2. La ficha sintetizada offline para -501 incluye pestaña de Ficha de crédito habilitada.
      final sintetica = await VisitasOffline.instancia.sintetizarFichaCliente(uid, -501);
      expect(sintetica, isNotNull);
      expect(sintetica!['ficha_disponible'], isTrue);
      expect(sintetica['ficha_puede_llenar'], isTrue);

      // 3. Vendedor guarda la Ficha de crédito para -501 sin conexión.
      final fichaMapa = <String, dynamic>{
        'fecha': '2026-12-30',
        'vendedor_nombre': 'Jesús Vendedor',
        'codigo_cliente': 'PROV-501',
        'razon_social': 'Autorepuestos Los Andes',
        'rif': 'J-50123456-7',
        'tipo_negocio': 'Autorepuestos',
        'direccion': 'Av. Las Américas, Mérida',
        'punto_referencia': 'Diagonal al elevado',
        'telefono_1': '0414-7778899',
        'contacto_1_nombre': 'Luis Méndez',
        'contacto_1_cargo': 'Propietario',
        'referencias_comerciales': const [
          {'marcas': 'Shell, Wix', 'distribuidor': 'Mayorista Occidente', 'confirmada_por': 'Carla'},
        ],
        'dias_solicitados': 15,
        'monto_solicitado': 800.0,
      };
      final estadoMapa = <String, dynamic>{
        'existe': true,
        'completa': true,
        'faltan': const <String>[],
        'llenos': 9,
        'total': 9,
      };
      final itemFc = await ColaFichaCreditoOffline.instancia.encolar(
        usuarioId: uid,
        clienteId: -501,
        clienteNombre: 'Autorepuestos Los Andes',
        camposPost: {
          'fecha': '2026-12-30',
          'razon_social': 'Autorepuestos Los Andes',
          'rif': 'J-50123456-7',
          'tipo_negocio': 'Autorepuestos',
          'direccion': 'Av. Las Américas, Mérida',
          'punto_referencia': 'Diagonal al elevado',
          'telefono_1': '0414-7778899',
          'contacto_1_nombre': 'Luis Méndez',
          'contacto_1_cargo': 'Propietario',
          'referencias_comerciales[0][marcas]': 'Shell, Wix',
          'referencias_comerciales[0][distribuidor]': 'Mayorista Occidente',
          'dias_solicitados': '15',
          'monto_solicitado': '800',
        },
        fichaMapa: fichaMapa,
        estadoMapa: estadoMapa,
        local: local,
      );

      // 4. Sobreponer la ficha en cola y generar PDF A4 oficial sin conexión.
      final sobrepuesta = ColaFichaCreditoOffline.aplicarSobreDatosFicha(sintetica, itemFc);
      expect((sobrepuesta['ficha_estado'] as Map)['pendiente_offline'], isTrue);
      final pdfBytes = PdfFichaCredito.generar(
        ficha: sobrepuesta['ficha_credito'] as Map<String, dynamic>,
        estado: sobrepuesta['ficha_estado'] as Map<String, dynamic>,
      );
      expect(latin1.decode(pdfBytes).startsWith('%PDF-1.4'), isTrue);
      expect(latin1.decode(pdfBytes), contains('Autorepuestos Los Andes'));

      // 5. Regresa la red: GestorColasOffline crea primero el cliente (idReal=910) y luego sube su ficha a /clientes/910/ficha-credito.
      final ordenRutas = <String>[];
      Map<String, String>? camposFichaRecibidos;
      final api = Api(
        cliente: MockClient((r) async {
          ordenRutas.add('${r.method} ${r.url.path}');
          if (r.url.path.endsWith('/rutas/chat/cliente-nuevo')) {
            return respuestaJson({
              'success': true,
              'cliente': {
                'id': 910,
                'nombre': 'Autorepuestos Los Andes',
                'telefono': '0414-7778899',
                'cedula': 'J-50123456-7',
                'direccion': 'Av. Las Américas, Mérida',
                'deposito_id': 17,
              },
            });
          }
          if (r.url.path.endsWith('/clientes/910/ficha-credito')) {
            camposFichaRecibidos = Uri.splitQueryString(r.body);
            return respuestaJson({
              'success': 1,
              'msg': 'Ficha guardada.',
              'estado': {'existe': true, 'completa': true, 'faltan': const [], 'llenos': 9, 'total': 9},
              'ficha': fichaMapa,
            });
          }
          return respuestaJson({'ok': true});
        }),
      )
        ..token = 'tok-b'
        ..cacheOffline = CacheOffline(local, usuarioId: () => uid);

      final subidos = await GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local);
      expect(subidos, 2);
      expect(ordenRutas, [
        'POST /api/chat/v1/rutas/chat/cliente-nuevo',
        'POST /api/chat/v1/clientes/910/ficha-credito',
      ]);
      expect(camposFichaRecibidos?['razon_social'], 'Autorepuestos Los Andes');
      expect(camposFichaRecibidos?['monto_solicitado'], '800');
      expect(GestorColasOffline.instancia.resumenMemoria(uid).total, 0);
      expect(DescargaSegundoPlano.instancia.ultimoJobRedProgramadoEnPrueba, isFalse);
    });
  });

  group('Bloque C · GestorColasOffline unificado (15 colas), vaciado sin pantalla y mutex global', () {
    test('vacía en modo headless (chats == null) mensajes del chat, Mi aviso, catálogo y deduplica llamadas concurrentes',
        () async {
      final local = AlmacenEnMemoria();
      const uid = 77;
      final dirAsi = Directory('${tmpRaiz.path}/asi_cola')..createSync(recursive: true);
      final colaAsi = ColaAsistencia(carpeta: () async => dirAsi);

      // 1. Encolar en distintas colas que antes no entraban sin pantalla o en resumenMemoria:
      final colaChat = ColaEnvio(Api(), local, uid);
      await colaChat.cargar();
      await colaChat.agregar(
        Pendiente(
          conv: 12,
          contenido: 'Llegué al cliente sin cobertura',
          clienteUuid: 'uuid-msg-1',
          fecha: DateTime.now(),
        ),
      );
      await CatalogoOffline.instancia.encolarPublicacion(
        local,
        uid,
        cuerpo: {'conv': '12', 'producto_id': '44'},
        resumen: 'Filtro Wix 51060',
      );
      final hoy = DateTime.now();
      final hoyYmd = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}-${hoy.day.toString().padLeft(2, '0')}';
      await local.guardar(
        MiAvisoEstado.claveColaDe(uid),
        jsonEncode({
          'fecha': hoyYmd,
          'escrito_en': '$hoyYmd 07:45:00',
          'campos': {
            'tipo': 'retraso',
            'motivo': 'Tráfico',
            'relato': 'Cola en la autopista',
            'llega_aprox': '08:30',
            'clave_cliente': 'aviso-uuid-77',
          },
        }),
      );
      await MiAvisoEstado.leerColaDe(local, uid);
      await colaAsi.encolar(
        MarcaPendiente(
          clave: 'marca-77-1',
          operador: uid,
          colaboradorId: 301,
          nombre: 'Ana Pérez',
          tipo: 'entrada',
          timestamp: hoy.millisecondsSinceEpoch,
          fecha: hoyYmd,
          descriptor: const [0.1, 0.2],
        ),
        _png1x1,
      );

      // Verificar insignia unificada en 0 ms y programación del JobService de Android.
      final resAntes = GestorColasOffline.instancia.resumenMemoria(uid);
      expect(resAntes.total, 4);
      expect(DescargaSegundoPlano.instancia.ultimoJobRedProgramadoEnPrueba, isTrue);

      final listaAntes = await GestorColasOffline.instancia.listarTodo(
        uid,
        local: local,
        colaAsistencia: colaAsi,
      );
      expect(listaAntes.map((e) => e.modulo), containsAll([
        'Mensajes del chat',
        'Publicaciones del catálogo',
        'Mi aviso de asistencia',
        'Asistencia biométrica',
      ]));

      // 2. Disparar DOS sincronizaciones concurrentes sin `ChatsEstado` (simulando JobService + tap manual).
      var postsMensaje = 0;
      var postsMiAviso = 0;
      var postsCatalogo = 0;
      var postsAsistencia = 0;

      final api = Api(
        cliente: MockClient((r) async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final p = r.url.path;
          if (p.endsWith('/ajax/enviar')) {
            postsMensaje++;
            return respuestaJson({
              'ok': true,
              'mensaje': {'id': 9001, 'conversacion_id': 12, 'usuario_id': uid, 'contenido': 'Llegué al cliente sin cobertura', 'tipo': 'texto'},
            });
          }
          if (p.endsWith('/ajax/catalogo_publicar')) {
            postsCatalogo++;
            return respuestaJson({'ok': true});
          }
          if (p.endsWith('/mi-panel/mi-aviso')) {
            postsMiAviso++;
            return respuestaJson({'ok': true, 'mensaje': 'Aviso registrado'});
          }
          if (p.endsWith('/asistencia/terminal/sync')) {
            postsAsistencia++;
            return respuestaJson({
              'ok': true,
              'resultados': const [
                {'clave': 'marca-77-1'},
              ],
              'errores': const [],
            });
          }
          return respuestaJson({'ok': true});
        }),
      )..token = 'tok-headless';

      final resultados = await Future.wait([
        GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local, colaAsistencia: colaAsi),
        GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local, colaAsistencia: colaAsi),
      ]);

      // Ambas llamadas comparten el mismo Future por el mutex global: cada endpoint recibe exactamente 1 POST.
      expect(resultados[0], 4);
      expect(resultados[1], 4);
      expect(postsMensaje, 1);
      expect(postsCatalogo, 1);
      expect(postsMiAviso, 1);
      expect(postsAsistencia, 1);

      final listaDespues = await GestorColasOffline.instancia.listarTodo(
        uid,
        local: local,
        colaAsistencia: colaAsi,
      );
      expect(listaDespues, isEmpty);
      expect(GestorColasOffline.instancia.resumenMemoria(uid).total, 0);
      expect(DescargaSegundoPlano.instancia.ultimoJobRedProgramadoEnPrueba, isFalse);

      // 3. También validar BandejaAvisos.sincronizarColasSinPantalla (punto de entrada del JobService).
      await local.guardar(
        'arranque',
        jsonEncode({
          'usuario': {'id': uid, 'nombre': 'Operador'},
          'admin': false,
        }),
      );
      final resJob = await BandejaAvisos.sincronizarColasSinPantalla(apiPrueba: api, localPrueba: local);
      expect(resJob.quedanPendientes, isFalse);
    });
  });

  group('Bloque D · Revisión gratis con fotos diferidas + vehículo provisional y limpieza de borradores', () {
    test('sube fotos local:, registra vehículo nuevo provisional y publica visita en orden al volver la red', () async {
      final local = AlmacenEnMemoria();
      const uid = 52;

      final origenCarro = File('${tmpRaiz.path}/cam_carro.png')..writeAsBytesSync(_png1x1);
      final origenFuga = File('${tmpRaiz.path}/cam_fuga.png')..writeAsBytesSync(_png1x1);

      // 1. Api sin red durante el trabajo en la fosa del taller.
      final apiSinRed = Api(
        cliente: MockClient((_) async => throw const SocketException('fosa sin wifi')),
      )..token = 'tok-mec';

      final sesion = SesionRevision(
        api: apiSinRed,
        catalogo: CatalogoRevision({
          'ubicaciones': const [
            {'id': 19, 'nombre': 'GHM TALLER'},
          ],
          'zonas': const [
            {
              'clave': 'capo',
              'titulo': 'Bajo el capó',
              'puntos': [
                {'clave': 'bateria', 'titulo': 'Batería'},
              ],
            },
          ],
        }),
        local: local,
        miId: uid,
      );

      final fotoCarroLocal = await sesion.subirFoto(origenCarro.path);
      final fotoPuntoLocal = await sesion.subirFoto(origenFuga.path);
      expect(RevisionGratisOffline.esFotoLocal(fotoCarroLocal.ref), isTrue);
      expect(RevisionGratisOffline.esFotoLocal(fotoPuntoLocal.ref), isTrue);

      // 2. Registrar carro provisional offline (idTemp = -9001) y encolar su revisión con foto diferida.
      ColaRevisionGratisOffline.instancia.registrarCarroProvisional(-9001, {
        'cedula': '20111222',
        'nombre': 'Marcos Cliente',
        'telefono': '04125556677',
        'marca': 'TOYOTA',
        'modelo': 'HILUX',
        'anio': '2019',
        'foto': fotoCarroLocal.ref,
        'location_id': '19',
      });

      final rev = RevisionNueva(vehiculoId: -9001, token: 'tok_rev_offline_52')
        ..locationId = 19
        ..cambio = false
        ..noMarca = true
        ..marcar('bateria', estadoAtencion);
      rev.puntos['bateria']!
        ..ref = fotoPuntoLocal.ref
        ..url = fotoPuntoLocal.url
        ..nota = 'Bornes sulfatados';

      await ColaRevisionGratisOffline.instancia.encolar(
        usuarioId: uid,
        tiendaId: 19,
        tiendaNombre: 'GHM TALLER',
        cliente: const {'nombre': 'Marcos Cliente', 'cedula': '20111222'},
        carro: const {'id': -9001, 'titulo': 'TOYOTA HILUX', 'anio': 2019},
        envioVisita: rev.aEnvio(),
        local: local,
      );

      expect(GestorColasOffline.instancia.resumenMemoria(uid).total, 1);

      // 3. Vuelve el Wi-Fi: verifica secuencia foto carro -> crear carro -> foto punto -> crear visita.
      final pasos = <String>[];
      var contadorFotos = 0;
      Map<String, dynamic>? bodyVisita;

      final apiOnline = Api(
        cliente: MockClient((http.BaseRequest req) async {
          final p = req.url.path;
          if (p.endsWith('/revision-gratis/foto')) {
            contadorFotos++;
            pasos.add('foto_$contadorFotos');
            return respuestaJson({'ok': true, 'ref': 'srv_ref_$contadorFotos', 'url': 'https://x.test/f$contadorFotos.jpg'});
          }
          if (p.endsWith('/revision-gratis/vehiculo')) {
            final r = req as http.Request;
            pasos.add('vehiculo:${r.bodyFields['foto']}');
            return respuestaJson({
              'ok': true,
              'vehiculo': {'id': 774, 'titulo': 'TOYOTA HILUX', 'anio': 2019},
            });
          }
          if (p.endsWith('/revision-gratis/visita')) {
            final r = req as http.Request;
            bodyVisita = jsonDecode(r.body) as Map<String, dynamic>;
            pasos.add('visita:${bodyVisita!['vehiculo_id']}');
            return respuestaJson({
              'ok': true,
              'visita': {'id': 331, 'zonas': const []},
            });
          }
          return respuestaJson({'ok': true});
        }),
      )..token = 'tok-mec';

      final subidas = await GestorColasOffline.instancia.sincronizarTodo(apiOnline, uid, local: local);
      expect(subidas, 1);
      expect(pasos, [
        'foto_1',
        'vehiculo:srv_ref_1',
        'foto_2',
        'visita:774',
      ]);
      expect(((bodyVisita!['puntos'] as Map)['bateria'] as Map)['foto'], 'srv_ref_2');
      expect(bodyVisita!['token'], 'tok_rev_offline_52');
      expect(GestorColasOffline.instancia.resumenMemoria(uid).total, 0);
    });

    test('Borrador.limpiarVencidos purga borradores > 7 días y respeta vigentes y conteos en cola', () async {
      final local = AlmacenEnMemoria();
      final ahora = DateTime(2026, 12, 30, 1, 5);
      final hace10Dias = ahora.subtract(const Duration(days: 10)).toIso8601String();
      final hace2Horas = ahora.subtract(const Duration(hours: 2)).toIso8601String();

      // 1. Borrador viejo (> 7 días) con carpeta y archivo en disco.
      await local.guardar('u35_borrador_visita', jsonEncode({'nota': 'vieja', '_guardado': hace10Dias}));
      final dirViejo = Directory('${Borrador.carpetaDePrueba!.path}/u35_borrador_visita')..createSync(recursive: true);
      final archViejo = File('${dirViejo.path}/foto.jpg')..writeAsBytesSync(_png1x1);
      archViejo.setLastModifiedSync(ahora.subtract(const Duration(days: 10)));

      // 2. Borrador reciente (2 horas) que NO debe borrarse.
      await local.guardar('u35_borrador_ficha_credito_88', jsonEncode({'ficha': {'razon_social': 'Activa'}, '_guardado': hace2Horas}));

      // 3. Borrador de conteo protegido por estar en `u35_conteos_offline_cola` (NO debe borrarse aunque sea viejo).
      await ColaConteosOffline.instancia.registrarClaveBorrador(local, 35, 'u35_borrador_conteo_9');
      await local.guardar(
        'u35_borrador_conteo_9',
        jsonEncode({
          'id': 9,
          'lineas': const [
            {'product_id': 1, 'variation_id': 1, 'contado': 5},
          ],
          '_guardado': hace10Dias,
        }),
      );

      final limpiados = await Borrador.limpiarVencidos(
        local: local,
        ahora: () => ahora,
      );

      expect(limpiados, greaterThanOrEqualTo(1));
      expect(dirViejo.existsSync(), isFalse);
      expect(await local.leer('u35_borrador_visita'), anyOf(isNull, isEmpty));
      expect(await local.leer('u35_borrador_ficha_credito_88'), isNotEmpty);
      expect(await local.leer('u35_borrador_conteo_9'), isNotEmpty);
    });
  });
}
