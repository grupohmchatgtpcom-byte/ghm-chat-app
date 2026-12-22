import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../api/cache_offline.dart';
import '../api/hora_servidor.dart';
import '../api/pos_offline.dart';
import '../api/visitas_offline.dart';
import '../asistencia/reloj_servidor.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';

/// La visita a un cliente (`rutas/chat`, `abrirVisita`, fase 6): lo que se contesta paso a paso y lo que se manda a
/// `rutas/evaluar/{cliente}` al guardar. Es la MISMA cuenta que el asistente de la web —`prepararItem`, `revisar`,
/// `recoger`, `conFacturasVencidas`, `guardarVisita`— y el servidor la vuelve a mirar con la misma regla
/// (`Visita::faltantes`): lo que cambie allí se cambia aquí.

/// Dónde está el teléfono, o por qué no se sabe. [estado]: `buscando`, `ok`, `pedir` (aún se puede pedir el permiso),
/// `denegada` (bloqueado: solo desde Ajustes), `apagado` (el GPS del teléfono) o `fallo` (sin señal).
class LecturaGps {
  const LecturaGps({required this.estado, this.lat, this.lon, this.precision});

  const LecturaGps.sin(this.estado)
      : lat = null,
        lon = null,
        precision = null;

  final String estado;
  final double? lat;
  final double? lon;
  final int? precision;

  bool get hay => estado == 'ok' && lat != null && lon != null;
}

typedef LeerGps = Future<LecturaGps> Function({bool pedirPermiso});

/// La ubicación del teléfono con el permiso de Android: alta precisión primero y, sin señal (bajo techo), otra vez
/// sin ella antes de rendirse, como la web. Nunca la «última conocida»: puede ser de horas antes y de otro sitio.
Future<LecturaGps> leerGpsDelTelefono({bool pedirPermiso = true}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return const LecturaGps.sin('apagado');
    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied && pedirPermiso) permiso = await Geolocator.requestPermission();
    if (permiso == LocationPermission.denied) return const LecturaGps.sin('pedir');
    if (permiso == LocationPermission.deniedForever) return const LecturaGps.sin('denegada');
    Position p;
    try {
      p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
    } on TimeoutException {
      p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 20)));
    }
    return LecturaGps(estado: 'ok', lat: p.latitude, lon: p.longitude, precision: p.accuracy.round());
  } on LocationServiceDisabledException {
    return const LecturaGps.sin('apagado');
  } on PermissionDeniedException {
    return const LecturaGps.sin('denegada');
  } catch (_) {
    return const LecturaGps.sin('fallo');
  }
}

/// Un campo de la rama de un sí/no (`{label, tipo}` de la plantilla: `text`, `number` o `textarea`).
class CampoSiNo {
  CampoSiNo(this.original) : label = aTexto(original['label']), tipo = aTexto(original['tipo']);

  /// Tal cual vino: se devuelve igual en `checklist_json` (`campos`, `campos_no`).
  final Map<String, dynamic> original;
  final String label;
  final String tipo;
}

class OpcionChecklist {
  OpcionChecklist(this.nombre);

  final String nombre;
  bool seleccionada = false;
}

/// Una pregunta de la plantilla, lista para contestarse (`prepararItem`).
class ItemVisita {
  ItemVisita.desde(Map<String, dynamic> i)
      : texto = aTexto(i['texto']),
        tipo = const ['si_no', 'checklist'].contains(aTexto(i['tipo'])) ? aTexto(i['tipo']) : 'puntuacion',
        puntosMax = math.max(1, aNum(i['puntos_max']) == 0 ? 10 : aNum(i['puntos_max']).toInt()),
        desplegar = i['desplegar'] != false,
        desplegarCuando = aTexto(i['desplegar_cuando']).isEmpty ? 'si' : aTexto(i['desplegar_cuando']),
        campos = [for (final c in aListaDeMapas(i['campos'])) CampoSiNo(c)],
        camposNo = [for (final c in aListaDeMapas(i['campos_no'])) CampoSiNo(c)],
        opciones = [
          for (final o in (i['opciones'] is List ? i['opciones'] as List : const []))
            OpcionChecklist(o is Map ? aTexto(o['nombre']) : aTexto(o)),
        ];

  final String texto;
  final String tipo;
  final int puntosMax;

  // Puntuación.
  int puntos = 0;
  String observacion = '';

  // Sí/no: nace en «No», como la web.
  String respuesta = 'no';
  final bool desplegar;
  final String desplegarCuando;
  List<CampoSiNo> campos;
  List<CampoSiNo> camposNo;
  final valores = <String, String>{};

  // Checklist.
  final List<OpcionChecklist> opciones;

  /// «¿El cliente tiene factura vencida?»: se reconoce por su TEXTO, como en la web y en `Visita::preguntaFacturaVencida`
  /// (la plantilla no da ids estables).
  bool get esFacturaVencida => tipo == 'si_no' && RegExp('factura', caseSensitive: false).hasMatch(texto) && RegExp('vencid', caseSensitive: false).hasMatch(texto);

  /// La rama que se ve de un sí/no (`ramaVisible`), o null.
  String? get ramaVisible => desplegar && (desplegarCuando == 'ambos' || desplegarCuando == respuesta) ? respuesta : null;

  List<CampoSiNo> get camposVisibles => switch (ramaVisible) { 'si' => campos, 'no' => camposNo, _ => const [] };

  /// Lo contestado, para el borrador (29 oct 2026). La pregunta se reconoce al volver por su texto y su tipo.
  Map<String, dynamic> aBorrador() => {
        'texto': texto,
        'tipo': tipo,
        'puntos': puntos,
        'observacion': observacion,
        'respuesta': respuesta,
        'valores': Map<String, String>.of(valores),
        'opciones': [for (final o in opciones) if (o.seleccionada) o.nombre],
      };

  void restaurar(Map<String, dynamic> b) {
    puntos = math.min(math.max(aInt(b['puntos']), 0), puntosMax);
    observacion = aTexto(b['observacion']);
    final r = aTexto(b['respuesta']);
    if (r == 'si' || r == 'no') respuesta = r;
    valores
      ..clear()
      ..addAll({for (final e in aMapa(b['valores']).entries) e.key: aTexto(e.value)});
    final elegidas = (b['opciones'] is List ? b['opciones'] as List : const []).map(aTexto).toSet();
    for (final o in opciones) {
      o.seleccionada = elegidas.contains(o.nombre);
    }
  }
}

class CategoriaVisita {
  CategoriaVisita(this.nombre, this.items);

  final String nombre;
  final List<ItemVisita> items;
}

/// Una factura vencida del cliente (`FacturasVencidas::deCliente`), con lo que se le anotó en ESTA visita.
class FacturaVencida {
  FacturaVencida.desde(Map<String, dynamic> f)
      : id = aInt(f['id']),
        tipo = aTexto(f['tipo']),
        numero = aTexto(f['numero']),
        fecha = aTexto(f['fecha']),
        vence = aTexto(f['vence']),
        diasVencidos = aInt(f['dias_vencidos']),
        total = aNum(f['total']),
        pagado = aNum(f['pagado']),
        saldo = aNum(f['saldo']),
        observaciones = aListaDeMapas(f['observaciones']);

  final int id;
  final String tipo;
  final String numero;
  final String fecha;
  final String vence;
  final int diasVencidos;
  final double total;
  final double pagado;
  final double saldo;
  List<Map<String, dynamic>> observaciones;

  /// Las de esta visita: su id viaja en `obs_factura[]` para atarlas a la visita al guardar.
  final obsVisita = <(int, String)>[];

  /// Como la mandó el servidor, con sus observaciones de ahora: así la guarda el borrador para abrir sin red.
  Map<String, dynamic> aJson() => {
        'id': id,
        'tipo': tipo,
        'numero': numero,
        'fecha': fecha,
        'vence': vence,
        'dias_vencidos': diasVencidos,
        'total': total,
        'pagado': pagado,
        'saldo': saldo,
        'observaciones': observaciones,
      };
}

/// Los resultados de la parada al cerrar (`RESULTADOS` de la web); el de «sin evaluación» lo pone la propia clase.
const resultadosVisita = {'cobro': '💵 Cobró', 'no_estaba': '🚫 No estaba', 'reagendar': '📅 Reagendar', 'otro': '📌 Otro'};

/// La clave del borrador de una visita (29 oct 2026): uno por persona, por cliente y por chat desde el que se abre.
String claveBorradorVisita(int miId, int cliente, int conv) => 'u${miId}_borrador_visita_cliente${cliente}_c$conv';

class VisitaEstado extends ChangeNotifier {
  VisitaEstado({
    required this.api,
    required this.clienteId,
    int parada = 0,
    this.rutaId = 0,
    this.conv = 0,
    LeerGps? leerGps,
    AlmacenLocal? local,
    this.miId = 0,
    this.colaVisitas,
    this.relojServidor,
    this.clienteRespaldo,
  })  : paradaId = parada,
        _leerGps = leerGps ?? leerGpsDelTelefono,
        _local = local,
        borrador = local != null && miId > 0 ? Borrador(local, clave: claveBorradorVisita(miId, clienteId, conv)) : null;

  final Api api;
  final int clienteId;

  /// La ruta de la parada, para marcar la llegada. La dice el servidor (`parada_ruta_id`): desde «Asignada» no es la
  /// del día. Lo que pase quien abre la visita queda solo de respaldo.
  int rutaId;
  final int conv;
  final LeerGps _leerGps;
  final AlmacenLocal? _local;
  final int miId;
  final ColaVisitasOffline? colaVisitas;
  final RelojServidor? relojServidor;
  final Map<String, dynamic>? clienteRespaldo;

  int paradaId;
  Map<String, dynamic>? datos;
  String? error;
  List<CategoriaVisita> cats = [];
  List<FacturaVencida> facturasVencidas = [];
  List<File?> fotos = [];
  List<Map<String, dynamic>> comprobantes = [];
  Map<String, dynamic>? descuento;
  String? descuentoAplicado;

  LecturaGps geo = const LecturaGps.sin('buscando');

  /// `evaluacion`, `sin_evaluacion` o `no_estaba` (`Visita::TIPOS`).
  String tipo = 'evaluacion';
  bool sinEvaluar = false;
  bool llegadaHecha = false;
  String? horaLlegada;
  bool llegadaPendiente = false;
  Map<String, dynamic>? descuentoPendiente;
  bool modoOffline = false;
  bool datosSintetizados = false;
  String resultado = '';
  String nota = '';
  String observacion = '';
  bool guardada = false;
  bool guardando = false;

  // Lo que se contesta de la dirección.
  bool? confirmo;
  bool guardarUbicacion = false;
  bool? esEntrega;
  String linkEntrega = '';

  /// 0 ubicación · 1 llegada · una por categoría · fotos · acciones · cierre.
  List<String> pasos = const [];
  int paso = 0;

  Map<String, dynamic> get cliente => aMapa(datos?['cliente']);
  String get moneda => aTexto(datos?['moneda']).isEmpty ? '\$' : aTexto(datos?['moneda']);
  int get radio => aInt(datos?['radio_metros']) > 0 ? aInt(datos?['radio_metros']) : 500;
  bool get hayGps => geo.hay;
  bool get hayFotos => fotos.any((f) => f != null);
  int get nFotos => fotos.where((f) => f != null).length;
  String get clavePaso => pasos.isEmpty ? '' : pasos[paso];

  // ── El borrador (29 oct 2026) ──
  //
  // Lo que se va llenando se guarda en el teléfono, como el cobro: si el envío falla (sin señal) y se sale, o Android
  // cierra la app (la cámara a veces lo hace), al volver a abrir la visita de ese cliente se ofrece seguirla. Va con
  // lo que dijo el servidor al abrir, así se puede terminar sin red, y con la ubicación tomada en el sitio de la visita.

  /// Null sin almacén o sin usuario: entonces no se guarda nada, como antes.
  final Borrador? borrador;

  /// Lo que la pantalla añade al borrador: el camino de «Atrás» y lo escrito en las observaciones de las facturas.
  Map<String, dynamic> Function()? deLaPantalla;

  /// Se eligió la clase de visita ([empezar]): desde ahí la visita va a medias y el borrador vale la pena.
  bool empezada = false;

  Map<String, dynamic>? _aRestaurar;
  Map<String, dynamic>? _pantallaGuardada;
  bool _borradorVivo = false;
  bool _borradorEscrito = false;
  bool _gpsDelBorrador = false;
  Future<void>? _descartando;
  bool _cerrada = false;

  /// El borrador de esta visita, si hay uno que valga la pena (uno vacío o caducado se borra sin preguntar).
  Future<Map<String, dynamic>?> leerBorrador() async {
    final b = borrador;
    if (b == null) return null;
    final d = await b.leer();
    if (d == null) return null;
    if (d['vale'] != true) {
      _descartando = b.descartar();
      return null;
    }
    return d;
  }

  /// «Seguir»: lo guardado va encima de lo que traiga [cargar] (sin red, de lo que se guardó del servidor).
  void seguirBorrador(Map<String, dynamic> b) {
    _aRestaurar = b;
    _borradorEscrito = true;
  }

  /// «Empezar otro»: fuera lo guardado y las copias de sus fotos.
  void descartarBorrador() {
    final b = borrador;
    if (b != null) _descartando = b.descartar();
  }

  /// Desde aquí cada cambio se guarda. Antes no: mientras se pregunta qué hacer con el que había, se pisaría.
  void activarBorrador() => _borradorVivo = true;

  /// La parte de la pantalla del borrador que se siguió, una sola vez (luego, null).
  Map<String, dynamic>? tomarPantallaGuardada() {
    final p = _pantallaGuardada;
    _pantallaGuardada = null;
    return p;
  }

  /// Hay algo que no se debe perder: se eligió la clase de visita (la llegada ya quedó marcada) o se escribió algo.
  bool get valeLaPena => empezada || hayFotos || linkEntrega.trim().isNotEmpty || nota.trim().isNotEmpty || observacion.trim().isNotEmpty;

  bool _debeGuardar() {
    if (borrador == null || !_borradorVivo || datos == null || guardada || _cerrada) return false;
    if (valeLaPena) _borradorEscrito = true;
    // Uno ya escrito se sigue guardando aunque se vacíe: si no, al volver saldría lo que se borró.
    return _borradorEscrito;
  }

  /// Guarda el borrador dentro de medio segundo (los cambios seguidos se juntan): lo llama cada cambio de la visita y
  /// cada tecla de sus cajas de texto.
  void borradorPronto() {
    if (_debeGuardar()) borrador!.guardarPronto(_datosDelBorrador);
  }

  /// Lo pendiente, ya: al cerrar la pantalla, al abrir la cámara y al irse la app a segundo plano (Android puede
  /// cerrarla mientras tanto).
  void guardarBorradorYa() {
    if (_debeGuardar()) unawaited(borrador!.guardar(_datosDelBorrador()));
  }

  Map<String, dynamic> _datosDelBorrador() => {
        'vale': valeLaPena,
        // Lo del servidor con lo que cambió en esta visita (las observaciones de las facturas, lo registrado y el
        // descuento especial): así se abre sin red.
        'datos': {
          ...?datos,
          'facturas_vencidas': [for (final f in facturasVencidas) f.aJson()],
          'comprobantes': comprobantes,
          'descuento_especial': descuento,
        },
        'tipo': tipo,
        'empezada': empezada,
        'llegada': llegadaHecha,
        if (horaLlegada != null) 'hora_llegada': horaLlegada,
        'llegada_pendiente': llegadaPendiente,
        if (descuentoPendiente != null) 'descuento_pendiente': descuentoPendiente,
        'resultado': resultado,
        'nota': nota,
        'observacion': observacion,
        'confirmo': confirmo,
        'guardar_ubicacion': guardarUbicacion,
        'es_entrega': esEntrega,
        'link_entrega': linkEntrega,
        'paso': clavePaso,
        if (geo.hay) 'gps': {'lat': geo.lat, 'lon': geo.lon, 'precision': geo.precision},
        'respuestas': [
          for (final c in cats) {'categoria': c.nombre, 'items': [for (final it in c.items) it.aBorrador()]},
        ],
        'obs_facturas': {
          for (final f in facturasVencidas)
            if (f.obsVisita.isNotEmpty) '${f.id}': [for (final o in f.obsVisita) [o.$1, o.$2]],
        },
        'fotos': [for (final f in fotos) f?.path ?? ''],
        'pantalla': deLaPantalla?.call() ?? const <String, dynamic>{},
      };

  /// Lo guardado, encima de lo que acaba de montar [cargar]. Las preguntas se buscan por su categoría y su texto: si la
  /// plantilla cambió entretanto, lo que ya no está se pierde y lo nuevo sale sin contestar.
  void _restaurar(Map<String, dynamic> b) {
    final t = aTexto(b['tipo']);
    if (const ['evaluacion', 'sin_evaluacion', 'no_estaba'].contains(t)) tipo = t;
    sinEvaluar = tipo != 'evaluacion';
    empezada = aBool(b['empezada']);
    llegadaHecha = aBool(b['llegada']);
    horaLlegada = aTexto(b['hora_llegada']).isEmpty ? null : aTexto(b['hora_llegada']);
    llegadaPendiente = aBool(b['llegada_pendiente']);
    descuentoPendiente = b['descuento_pendiente'] is Map ? Map<String, dynamic>.from(aMapa(b['descuento_pendiente'])) : null;
    resultado = aTexto(b['resultado']);
    nota = aTexto(b['nota']);
    observacion = aTexto(b['observacion']);
    confirmo = b['confirmo'] is bool ? b['confirmo'] as bool : null;
    guardarUbicacion = aBool(b['guardar_ubicacion']);
    esEntrega = b['es_entrega'] is bool ? b['es_entrega'] as bool : null;
    linkEntrega = aTexto(b['link_entrega']);

    final respuestas = aListaDeMapas(b['respuestas']);
    for (var ci = 0; ci < cats.length; ci++) {
      final c = cats[ci];
      final g = _laMisma(respuestas, ci, (x) => aTexto(x['categoria']) == c.nombre);
      if (g == null) continue;
      final items = aListaDeMapas(g['items']);
      for (var ii = 0; ii < c.items.length; ii++) {
        final it = c.items[ii];
        final gi = _laMisma(items, ii, (x) => aTexto(x['texto']) == it.texto && aTexto(x['tipo']) == it.tipo);
        if (gi != null) it.restaurar(gi);
      }
    }

    final obs = aMapa(b['obs_facturas']);
    for (final f in facturasVencidas) {
      final l = obs['${f.id}'];
      if (l is! List) continue;
      f.obsVisita
        ..clear()
        ..addAll([for (final o in l) if (o is List && o.length == 2) (aInt(o[0]), aTexto(o[1]))]);
    }

    // Las fotos que sigan en el teléfono, cada una en su hueco (si ya no cabe, en el primero libre).
    final rutas = b['fotos'] is List ? (b['fotos'] as List).map(aTexto).toList() : const <String>[];
    final sobran = <String>[];
    for (var i = 0; i < rutas.length; i++) {
      if (Borrador.queExisten([rutas[i]]).isEmpty) continue;
      if (i < fotos.length) {
        fotos[i] = File(rutas[i]);
      } else {
        sobran.add(rutas[i]);
      }
    }
    for (final r in sobran) {
      final libre = fotos.indexOf(null);
      if (libre < 0) break;
      fotos[libre] = File(r);
    }

    final gps = aMapa(b['gps']);
    if (gps['lat'] is num && gps['lon'] is num) {
      geo = LecturaGps(estado: 'ok', lat: aNum(gps['lat']), lon: aNum(gps['lon']), precision: gps['precision'] is num ? aInt(gps['precision']) : null);
      _gpsDelBorrador = true;
    }

    final p = pasos.indexOf(aTexto(b['paso']));
    paso = p >= 0 ? p : 0;
    _pantallaGuardada = aMapa(b['pantalla']);
  }

  /// La de [lista] en la posición [i] si es la misma ([igual]); si no, la primera que lo sea.
  static Map<String, dynamic>? _laMisma(List<Map<String, dynamic>> lista, int i, bool Function(Map<String, dynamic>) igual) =>
      i < lista.length && igual(lista[i]) ? lista[i] : lista.where(igual).firstOrNull;

  /// La foto [ruta] en el hueco [i]. Con borrador va una COPIA en su carpeta: la cámara la deja en la caché, que Android
  /// vacía, y el borrador apuntaría a nada. Si la copia falla, la original, como antes.
  Future<void> ponerFoto(int i, String ruta) async {
    var r = ruta;
    final b = borrador;
    if (b != null) {
      try {
        // Un «Empezar otro» que todavía borra la carpeta se llevaría la copia nueva.
        final d = _descartando;
        if (d != null) await d;
        r = await b.copiar(ruta);
      } catch (_) {
        // Sin copia: la original.
      }
    }
    if (_cerrada || i < 0 || i >= fotos.length) return;
    fotos[i] = File(r);
    notifyListeners();
  }

  Future<void> cargar() async {
    Map<String, dynamic>? d;
    if (clienteId < 0) {
      final guardados = aMapa(_aRestaurar?['datos']);
      if (guardados.isNotEmpty) {
        d = guardados;
        modoOffline = true;
      } else {
        final deOffline = await VisitasOffline.instancia.obtenerDatosEvaluacion(
          miId > 0 ? miId : 1,
          clienteId,
          paradaId: paradaId,
          rutaId: rutaId,
          clienteRespaldo: clienteRespaldo,
        );
        if (deOffline != null) {
          d = deOffline;
          modoOffline = true;
          datosSintetizados = aBool(deOffline['_sintetizado']);
        } else {
          error = 'No se pudo preparar la plantilla local para el cliente nuevo.';
        }
      }
      if (d != null) {
        _montar(d);
        final b = _aRestaurar;
        _aRestaurar = null;
        if (b != null) _restaurar(b);
        error = null;
      }
      notifyListeners();
      if (datos != null && !_gpsDelBorrador) unawaited(pedirUbicacion());
      return;
    }
    try {
      d = exigirExito(await api.get('/rutas/evaluar/$clienteId/datos', query: {if (paradaId > 0) 'parada': '$paradaId'}));
      if (esRespuestaOffline(d)) {
        modoOffline = true;
      } else if (miId > 0 && colaVisitas != null) {
        unawaited(VisitasOffline.instancia.aprenderDeDatos(miId, clienteId, d));
      }
    } on ApiError catch (e) {
      // Sin red: 1) borrador; 2) ruta/cartera/plantilla offline pre-descargada (o sintetizada si hay ColaVisitasOffline).
      final guardados = aMapa(_aRestaurar?['datos']);
      if (e.sinRed && guardados.isNotEmpty) {
        d = guardados;
        modoOffline = true;
      } else if (e.sinRed && colaVisitas != null) {
        final deOffline = await VisitasOffline.instancia.obtenerDatosEvaluacion(
          miId,
          clienteId,
          paradaId: paradaId,
          rutaId: rutaId,
          clienteRespaldo: clienteRespaldo,
        );
        if (deOffline != null) {
          d = deOffline;
          modoOffline = true;
          datosSintetizados = aBool(deOffline['_sintetizado']);
        } else {
          error = '${e.avisoCorto}. Inténtalo de nuevo.';
        }
      } else {
        error = e.status == 403 ? (e.mensaje.isEmpty ? 'Tu rol no puede registrar visitas.' : e.mensaje) : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
    if (d != null) {
      _montar(d);
      final b = _aRestaurar;
      _aRestaurar = null;
      if (b != null) _restaurar(b);
      error = null;
    }
    notifyListeners();
    // La ubicación de un borrador es la del sitio de la visita: no se cambia por la de ahora.
    if (datos != null && !_gpsDelBorrador) unawaited(pedirUbicacion());
  }

  void _montar(Map<String, dynamic> d) {
    datos = d;
    paradaId = aInt(d['parada_id']) > 0 ? aInt(d['parada_id']) : paradaId;
    if (aInt(d['parada_ruta_id']) > 0) rutaId = aInt(d['parada_ruta_id']);
    cats = [
      for (final c in aListaDeMapas(d['plantilla'])) CategoriaVisita(aTexto(c['nombre']), [for (final i in aListaDeMapas(c['items'])) ItemVisita.desde(i)]),
    ];
    facturasVencidas = [for (final f in aListaDeMapas(d['facturas_vencidas'])) FacturaVencida.desde(f)];
    // La pregunta de la factura vencida: sus campos sueltos de la plantilla sobran (debajo van las facturas con su
    // observación), y nace en «Sí» cuando el sistema ya sabe que tiene vencidas.
    for (final c in cats) {
      for (final it in c.items.where((x) => x.esFacturaVencida)) {
        it.campos = [];
        it.camposNo = [];
        if (facturasVencidas.isNotEmpty) it.respuesta = 'si';
      }
    }
    final max = aInt(d['max_fotos']) > 0 ? aInt(d['max_fotos']) : 4;
    fotos = List<File?>.filled(max, null);
    comprobantes = aListaDeMapas(d['comprobantes']);
    sincronizarComprobantesLocales();
    descuento = d['descuento_especial'] is Map ? aMapa(d['descuento_especial']) : null;
    pasos = ['ubicacion', 'llegada', for (var i = 0; i < cats.length; i++) 'cat$i', 'fotos', 'acciones', 'cierre'];
    paso = 0;
  }

  Future<void> pedirUbicacion({bool pedirPermiso = true}) async {
    geo = const LecturaGps.sin('buscando');
    notifyListeners();
    final l = await _leerGps(pedirPermiso: pedirPermiso);
    geo = l;
    notifyListeners();
  }

  /// Metros entre donde estoy y la dirección guardada del cliente; null si falta alguna de las dos.
  int? metrosAlCliente() {
    final p = aTexto(cliente['position']).split(',').map((x) => double.tryParse(x.trim())).toList();
    if (p.length != 2 || p[0] == null || p[1] == null || !hayGps) return null;
    const radioTierra = 6371000.0;
    const r = math.pi / 180;
    final lat1 = p[0]!, lon1 = p[1]!, lat2 = geo.lat!, lon2 = geo.lon!;
    final dLat = (lat2 - lat1) * r, dLon = (lon2 - lon1) * r;
    final h = math.pow(math.sin(dLat / 2), 2) + math.cos(lat1 * r) * math.cos(lat2 * r) * math.pow(math.sin(dLon / 2), 2);
    return (2 * radioTierra * math.asin(math.min(1, math.sqrt(h)))).round();
  }

  void contestarUbicacion(bool estoy) {
    confirmo = estoy;
    if (!estoy) {
      guardarUbicacion = false;
      esEntrega = null;
      linkEntrega = '';
    }
    notifyListeners();
  }

  /// Registrar implica estar ahí: no se fija la dirección de un sitio en el que no estás.
  void registrarUbicacionFija() {
    confirmo = true;
    guardarUbicacion = true;
    notifyListeners();
  }

  void contestarEntrega(bool misma) {
    esEntrega = misma;
    notifyListeners();
  }

  void irA(String clave) {
    final i = pasos.indexOf(clave);
    if (i >= 0) paso = i;
    notifyListeners();
  }

  void siguiente() {
    if (paso < pasos.length - 1) paso++;
    notifyListeners();
  }

  /// Empieza la visita con su clase. La llegada a la parada no bloquea nada si falla.
  Future<void> empezar(String clase) async {
    empezada = true;
    tipo = clase;
    sinEvaluar = clase != 'evaluacion';
    horaLlegada ??= HoraServidor.formatoSql();
    if (clase == 'sin_evaluacion' && resultado.isEmpty) resultado = 'sin_evaluacion';
    if (clase == 'no_estaba' && resultado.isEmpty) resultado = 'no_estaba';
    await registrarLlegada();
    // Sin evaluación o con el local cerrado, primero la foto de constancia.
    if (clase == 'evaluacion') {
      siguiente();
    } else {
      irA('fotos');
    }
  }

  Future<void> registrarLlegada() async {
    horaLlegada ??= HoraServidor.formatoSql();
    if (llegadaHecha || paradaId <= 0 || rutaId <= 0) return;
    llegadaHecha = true;
    try {
      await api.post('/rutas/planificadas/$rutaId/clientes/$paradaId/llegada', {
        'hora_llegada': horaLlegada!,
      });
    } on ApiError catch (e) {
      if (e.sinRed && colaVisitas != null) {
        llegadaPendiente = true;
        modoOffline = true;
      }
      // La llegada no bloquea la visita.
    }
  }

  /// Lo que le falta a una categoría (`revisarCategoria`).
  List<String> revisarCategoria(int ci) {
    final fallos = <String>[];
    for (final it in cats[ci].items) {
      if (it.tipo == 'puntuacion' && it.observacion.trim().isEmpty) {
        fallos.add('Falta la observación en: ${it.texto}');
      } else if (it.tipo == 'si_no') {
        for (final cp in it.camposVisibles) {
          if ((it.valores[cp.label] ?? '').trim().isEmpty) fallos.add('Falta «${cp.label}» en: ${it.texto}');
        }
      } else if (it.tipo == 'checklist' && !it.opciones.any((o) => o.seleccionada)) {
        fallos.add('Elige al menos una opción en: ${it.texto}');
      }
      if (it.esFacturaVencida) {
        for (final f in facturasVencidas.where((f) => f.obsVisita.isEmpty)) {
          fallos.add('Falta la observación de la ${(f.tipo.isEmpty ? 'factura' : f.tipo).toLowerCase()} ${f.numero}');
        }
      }
    }
    return fallos;
  }

  /// ¿Le falta algo a esta pregunta? Para marcarla en rojo.
  bool faltaEn(ItemVisita it) {
    if (it.tipo == 'puntuacion') return it.observacion.trim().isEmpty;
    if (it.tipo == 'si_no') return it.camposVisibles.any((cp) => (it.valores[cp.label] ?? '').trim().isEmpty);
    return !it.opciones.any((o) => o.seleccionada);
  }

  List<String> revisar() => [for (var i = 0; i < cats.length; i++) ...revisarCategoria(i)];

  ({int puntos, int maximo, int pct}) puntuar() {
    var puntos = 0, maximo = 0;
    for (final c in cats) {
      for (final it in c.items.where((x) => x.tipo == 'puntuacion')) {
        puntos += it.puntos;
        maximo += it.puntosMax;
      }
    }
    return (puntos: puntos, maximo: maximo, pct: maximo == 0 ? 0 : (puntos / maximo * 100).round());
  }

  /// El `checklist_json` (`recoger`), con la forma que lee `Visita::puntuar` y `Visita::faltantes`.
  List<Map<String, dynamic>> recoger() => [
        for (final c in cats)
          {
            'categoria': c.nombre,
            'items': [
              for (final it in c.items)
                if (it.tipo == 'si_no')
                  _conFacturasVencidas(it, {
                    'texto': it.texto,
                    'tipo': 'si_no',
                    'respuesta': it.respuesta,
                    'valores': [for (final cp in it.camposVisibles) {'label': cp.label, 'valor': (it.valores[cp.label] ?? '').trim()}],
                    'desplegar': it.desplegar,
                    'desplegar_cuando': it.desplegarCuando,
                    'campos': [for (final cp in it.campos) cp.original],
                    'campos_no': [for (final cp in it.camposNo) cp.original],
                    'puntos_max': 0,
                  })
                else if (it.tipo == 'checklist')
                  {
                    'texto': it.texto,
                    'tipo': 'checklist',
                    'opciones': [for (final o in it.opciones) {'nombre': o.nombre, 'seleccionada': o.seleccionada}],
                  }
                else
                  {'texto': it.texto, 'tipo': 'puntuacion', 'puntos': it.puntos, 'puntos_max': it.puntosMax, 'observacion': it.observacion.trim()},
            ],
          },
      ];

  /// Lo de las facturas vencidas queda EN la visita: cómo estaba cada una ese día y lo que se le anotó
  /// (`conFacturasVencidas`). Va en `valores`, que el historial ya pinta como «etiqueta: valor», y siempre a la vista.
  Map<String, dynamic> _conFacturasVencidas(ItemVisita it, Map<String, dynamic> r) {
    if (!it.esFacturaVencida || facturasVencidas.isEmpty) return r;
    final m = moneda;
    return r
      ..['valores'] = [
        for (final f in facturasVencidas)
          {
            'label': '${f.tipo} ${f.numero} · ${f.diasVencidos}${f.diasVencidos == 1 ? ' día' : ' días'} vencida',
            'valor': 'Total $m ${formatoMonto(f.total)} · abonado $m ${formatoMonto(f.pagado)} · debe $m ${formatoMonto(f.saldo)}'
                '${f.obsVisita.isEmpty ? '' : ' · Observación: ${f.obsVisita.map((o) => o.$2).join(' / ')}'}',
          },
      ]
      ..['desplegar'] = true
      ..['desplegar_cuando'] = 'ambos'
      ..['facturas_vencidas'] = [
        for (final f in facturasVencidas)
          {
            'id': f.id,
            'numero': f.numero,
            'fecha': f.fecha,
            'vence': f.vence.isEmpty ? null : f.vence,
            'dias_vencidos': f.diasVencidos,
            'total': f.total,
            'pagado': f.pagado,
            'saldo': f.saldo,
            'observaciones': [for (final o in f.obsVisita) o.$2],
          },
      ];
  }

  /// Lo que falta para poder guardar (`guardarVisita`).
  List<String> faltaParaGuardar() => [
        if (resultado.isEmpty) 'Elige cómo terminó la visita.',
        if (tipo == 'evaluacion') ...revisar(),
        if (!hayGps) 'Hace falta la ubicación del teléfono: enciéndela, da permiso y vuelve al primer paso para reintentar.',
        if (!hayFotos) tipo == 'no_estaba' ? 'Hace falta al menos una foto del local cerrado.' : 'Hace falta al menos una foto de la visita.',
      ];

  /// Los campos del formulario, uno por uno como el `FormData` de la web.
  Map<String, String> camposDelEnvio() {
    final c = <String, String>{
      'checklist_json': jsonEncode(tipo == 'evaluacion' ? recoger() : const []),
      'latitud': '${geo.lat ?? ''}',
      'longitud': '${geo.lon ?? ''}',
      'observacion': !hayFotos && observacion.trim().isEmpty ? nota.trim() : observacion,
      'resultado': resultado,
      'nota_visita': nota,
      'tipo': tipo,
    };
    var n = 0;
    for (final f in facturasVencidas) {
      for (final o in f.obsVisita) {
        if (o.$1 > 0) c['obs_factura[${n++}]'] = '${o.$1}';
      }
    }
    if (confirmo != null) c['confirmo_ubicacion'] = confirmo! ? '1' : '0';
    if (guardarUbicacion) c['guardar_ubicacion'] = '1';
    if (esEntrega == true) c['es_entrega'] = '1';
    if (esEntrega == false && linkEntrega.trim().isNotEmpty) c['link_entrega'] = linkEntrega.trim();
    if (paradaId > 0) c['parada_id'] = '$paradaId';
    if (conv > 0) c['chat_conv'] = '$conv';
    return c;
  }

  /// Guarda la visita; devuelve la respuesta del servidor (`msg`, `ficha_chat`) o la encola offline con su hora real si
  /// no hay señal y hay [colaVisitas]. Lanza [ApiError] en fallos reales o sin cola habilitada.
  Future<Map<String, dynamic>> guardar({void Function(double)? alProgreso}) async {
    guardando = true;
    notifyListeners();
    try {
      final elegidas = fotos.whereType<File>().toList();

      // Si había observaciones de facturas o descuento anotados offline pero la señal ya volvió antes de guardar,
      // intenta subirlos primero para adjuntar los IDs reales. Si vuelve a caer la red, encola todo junto abajo.
      if (colaVisitas != null) {
        try {
          if (llegadaPendiente && rutaId > 0 && paradaId > 0) {
            await api.post('/rutas/planificadas/$rutaId/clientes/$paradaId/llegada', {
              if (horaLlegada != null) 'hora_llegada': horaLlegada!,
            });
            llegadaPendiente = false;
          }
          if (descuentoPendiente != null) {
            await api.post('/rutas/evaluar/$clienteId/descuento-especial', {
              'aplica': aTexto(descuentoPendiente!['aplica']),
              'contado': aTexto(descuentoPendiente!['contado']),
              'credito': aTexto(descuentoPendiente!['credito']),
            });
            descuentoPendiente = null;
          }
          for (final f in facturasVencidas) {
            for (var idx = 0; idx < f.obsVisita.length; idx++) {
              final o = f.obsVisita[idx];
              if (o.$1 > 0) continue;
              final rObs = exigirExito(await api.post('/rutas/evaluar/$clienteId/factura/${f.id}/observacion', {'observacion': o.$2}));
              f.obsVisita[idx] = (aInt(rObs['nueva']), o.$2);
            }
          }
        } on ApiError catch (e) {
          if (!e.sinRed) rethrow;
          return await _encolarOffline(elegidas);
        }
      }

      if (clienteId < 0 && colaVisitas != null) {
        final resOff = await _encolarOffline(elegidas);
        unawaited(colaVisitas!.sincronizar(api, miId, local: _local));
        return resOff;
      }

      try {
        final r = exigirExito(await api.enviarConFotos(
          '/rutas/evaluar/$clienteId',
          campos: camposDelEnvio(),
          fotos: elegidas,
          nombres: [for (var i = 0; i < elegidas.length; i++) 'visita.jpg'],
          alProgreso: alProgreso,
        ));
        guardada = true;
        // Guardada: fuera el borrador y las copias de sus fotos (ya subieron). Si el envío falla, se queda.
        final b = borrador;
        if (b != null) {
          b.cerrar();
          unawaited(b.descartar());
        }
        return r;
      } on ApiError catch (e) {
        if (e.sinRed && colaVisitas != null) {
          return await _encolarOffline(elegidas);
        }
        rethrow;
      }
    } finally {
      guardando = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _encolarOffline(List<File> elegidas) async {
    final ahora = HoraServidor.ahora();
    final fechaSql = HoraServidor.formatoSql(ahora);
    final sello = await relojServidor?.ahora();
    final obsPendientes = <Map<String, dynamic>>[
      for (final f in facturasVencidas)
        for (final o in f.obsVisita)
          if (o.$1 <= 0) {'factura_id': f.id, 'texto': o.$2, 'id_servidor': 0},
    ];
    final nombreCli = aTexto(cliente['nombre']).isEmpty ? 'Cliente #$clienteId' : aTexto(cliente['nombre']);
    await colaVisitas!.encolar(
      usuarioId: miId,
      clienteId: clienteId,
      clienteNombre: nombreCli,
      paradaId: paradaId,
      rutaId: rutaId,
      conv: conv,
      tipo: tipo,
      resultado: resultado,
      nota: nota,
      fechaVisita: fechaSql,
      horaLlegada: horaLlegada,
      timestampMs: sello?.ms ?? ahora.millisecondsSinceEpoch,
      relojSello: sello?.sello,
      horaVerificada: sello?.verificada ?? HoraServidor.conocida,
      llegadaPendiente: llegadaPendiente,
      obsFacturasPendientes: obsPendientes,
      descuentoPendiente: descuentoPendiente,
      campos: camposDelEnvio(),
      fotos: elegidas,
      local: _local,
    );
    guardada = true;
    final b = borrador;
    if (b != null) {
      b.cerrar();
      unawaited(b.descartar());
    }
    final horaCorta = fechaSql.length >= 16 ? fechaSql.substring(11, 16) : fechaSql;
    return {
      'success': 1,
      'encolada_offline': true,
      'hora_guardada': horaCorta,
      'msg': 'Sin conexión: visita guardada con hora $horaCorta. Se subirá sola al volver internet.',
    };
  }

  /// La observación de una factura vencida; devuelve el error o null.
  Future<String?> guardarObsFactura(FacturaVencida f, String texto) async {
    final t = texto.trim();
    if (t.isEmpty) return 'Escribe la observación.';
    try {
      final r = exigirExito(await api.post('/rutas/evaluar/$clienteId/factura/${f.id}/observacion', {'observacion': t}));
      f.observaciones = aListaDeMapas(r['observaciones']);
      f.obsVisita.add((aInt(r['nueva']), t));
      notifyListeners();
      return null;
    } on ApiError catch (e) {
      if (e.sinRed && colaVisitas != null) {
        f.obsVisita.add((-1, t));
        f.observaciones = [
          ...f.observaciones,
          {'observacion': t, 'texto': t, 'usuario': 'Guardada sin señal', 'fecha': HoraServidor.formatoSql()},
        ];
        modoOffline = true;
        notifyListeners();
        return null;
      }
      return e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje;
    }
  }

  /// El descuento especial del cliente desde la visita; devuelve el error o null.
  Future<String?> guardarDescuento({required bool aplica, required double contado, required double credito}) async {
    final de = descuento ?? const <String, dynamic>{};
    if (aplica) {
      if (contado < 0 || contado > 100 || credito < 0 || credito > 100) return 'Cada descuento va de 0 a 100 %.';
      final tc = de['tope_contado'], tk = de['tope_credito'];
      if (tc != null && contado > aNum(tc) + 0.001) {
        return 'El descuento al contado (${porcentaje(contado)}) pasa del descuento general: el «+ de gerentes» al contado del día es ${porcentaje(aNum(tc))}. Escríbalo otra vez.';
      }
      if (tk != null && credito > aNum(tk) + 0.001) {
        return 'El descuento a crédito (${porcentaje(credito)}) pasa del descuento general: el «+ de gerentes» a crédito del día es ${porcentaje(aNum(tk))}. Escríbalo otra vez.';
      }
    }
    try {
      final r = exigirExito(await api.post('/rutas/evaluar/$clienteId/descuento-especial', {
        'aplica': aplica ? '1' : '0',
        'contado': '$contado',
        'credito': '$credito',
      }));
      descuento = aMapa(r['estado']);
      descuentoPendiente = null;
      descuentoAplicado = aTexto(r['msg']);
      notifyListeners();
      return null;
    } on ApiError catch (e) {
      if (e.sinRed && colaVisitas != null) {
        descuentoPendiente = {'aplica': aplica ? '1' : '0', 'contado': '$contado', 'credito': '$credito'};
        descuento = {...?descuento, 'aplica': aplica, 'vigente': aplica, 'contado': contado, 'credito': credito};
        descuentoAplicado = aplica ? 'Descuento guardado sin señal (se subirá con la visita).' : 'Descuento quitado sin señal.';
        modoOffline = true;
        notifyListeners();
        return null;
      }
      return e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje;
    }
  }

  /// «Pasar a pedido» una cotización de esta visita; devuelve el mensaje del servidor.
  Future<String> convertirCotizacion(int id) async {
    final r = exigirExito(await api.post('/rutas/cotizacion/$id/a-pedido'));
    for (final c in comprobantes.where((c) => aTexto(c['tipo']) == 'cotizacion' && aInt(c['id']) == id)) {
      c['tipo'] = 'pedido';
      c['folio'] = aTexto(r['folio']);
      c['estado'] = 'Pedido';
    }
    notifyListeners();
    return aTexto(r['msg']);
  }

  /// Fusiona pedidos, cotizaciones o solicitudes POP de este cliente en espera dentro de [ColaPedidosOffline].
  void sincronizarComprobantesLocales() {
    if (miId <= 0 || clienteId == 0) return;
    final locales = ColaPedidosOffline.instancia.pendientesDeCliente(miId, clienteId);
    if (locales.isEmpty) return;
    final existentes = {
      for (final c in comprobantes)
        if (aTexto(c['_clave_envio']).isNotEmpty) aTexto(c['_clave_envio']),
    };
    var agrego = false;
    for (final p in locales) {
      if (existentes.contains(p.claveEnvio)) continue;
      comprobantes.add({
        '_clave_envio': p.claveEnvio,
        '_pendiente_offline': true,
        'tipo': p.tipo == 'cotizacion' ? 'cotizacion' : 'pedido',
        'pop': p.tipo == 'pop' || p.tipo == 'comodato',
        'folio': '⏳ En cola (${p.horaCorta})',
        'total': p.totalEstimado,
        'costo': p.costoEstimado,
        'estado': 'Pendiente de señal',
        'vigente': false,
        'negociacion': {
          'base': p.tipo == 'pop' || p.tipo == 'comodato'
              ? p.etiquetaTipo
              : '${p.condicion == 'credito' ? 'Crédito' : 'Contado'} · ${p.moneda == 'mixta' ? 'Pago múltiple' : (p.moneda == 'bcv' ? 'BCV' : 'Divisa')}',
        },
      });
      agrego = true;
    }
    if (agrego && resultado.isEmpty) resultado = 'otro';
  }

  /// Lo que quedó registrado en esta visita (un pedido o un cobro hecho en la web al volver a la app).
  Future<void> refrescarComprobantes() async {
    if (clienteId < 0) {
      sincronizarComprobantesLocales();
      notifyListeners();
      return;
    }
    try {
      final d = exigirExito(await api.get('/rutas/evaluar/$clienteId/datos', query: {if (paradaId > 0) 'parada': '$paradaId'}));
      if (!esRespuestaOffline(d)) {
        final antes = comprobantes.length;
        comprobantes = aListaDeMapas(d['comprobantes']);
        if (comprobantes.length > antes && resultado.isEmpty) {
          resultado = comprobantes.any((c) => aTexto(c['tipo']) == 'cobro') ? 'cobro' : 'otro';
        }
      }
      sincronizarComprobantesLocales();
      notifyListeners();
    } on ApiError {
      sincronizarComprobantesLocales();
      notifyListeners();
    }
  }

  void cambio() => notifyListeners();

  /// Cada cambio repinta y guarda el borrador. Ya cerrada la pantalla, nada (una ubicación que llega tarde).
  @override
  void notifyListeners() {
    if (_cerrada) return;
    super.notifyListeners();
    borradorPronto();
  }

  /// Sin enviar, lo pendiente del borrador se guarda ya, sin esperar el medio segundo.
  @override
  void dispose() {
    guardarBorradorYa();
    borrador?.cerrar();
    _cerrada = true;
    super.dispose();
  }
}

/// «5,5 %», como la web (`pctTxt`).
String porcentaje(num v) {
  var t = ((v * 100).round() / 100).toString();
  if (t.endsWith('.0')) t = t.substring(0, t.length - 2);
  return '${t.replaceAll('.', ',')} %';
}
