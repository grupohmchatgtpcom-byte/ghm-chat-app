import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api/api.dart';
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
}

/// Los resultados de la parada al cerrar (`RESULTADOS` de la web); el de «sin evaluación» lo pone la propia clase.
const resultadosVisita = {'cobro': '💵 Cobró', 'no_estaba': '🚫 No estaba', 'reagendar': '📅 Reagendar', 'otro': '📌 Otro'};

class VisitaEstado extends ChangeNotifier {
  VisitaEstado({required this.api, required this.clienteId, int parada = 0, this.rutaId = 0, this.conv = 0, LeerGps? leerGps})
      : paradaId = parada,
        _leerGps = leerGps ?? leerGpsDelTelefono;

  final Api api;
  final int clienteId;

  /// La ruta de la parada, para marcar la llegada. La dice el servidor (`parada_ruta_id`): desde «Asignada» no es la
  /// del día. Lo que pase quien abre la visita queda solo de respaldo.
  int rutaId;
  final int conv;
  final LeerGps _leerGps;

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

  Future<void> cargar() async {
    try {
      final d = exigirExito(await api.get('/rutas/evaluar/$clienteId/datos', query: {if (paradaId > 0) 'parada': '$paradaId'}));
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
      descuento = d['descuento_especial'] is Map ? aMapa(d['descuento_especial']) : null;
      pasos = ['ubicacion', 'llegada', for (var i = 0; i < cats.length; i++) 'cat$i', 'fotos', 'acciones', 'cierre'];
      paso = 0;
      error = null;
    } on ApiError catch (e) {
      error = e.status == 403 ? (e.mensaje.isEmpty ? 'Tu rol no puede registrar visitas.' : e.mensaje) : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
    notifyListeners();
    if (datos != null) unawaited(pedirUbicacion());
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
    tipo = clase;
    sinEvaluar = clase != 'evaluacion';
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
    if (llegadaHecha || paradaId <= 0 || rutaId <= 0) return;
    llegadaHecha = true;
    try {
      await api.post('/rutas/planificadas/$rutaId/clientes/$paradaId/llegada');
    } on ApiError {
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

  /// Guarda la visita; devuelve la respuesta del servidor (`msg`, `ficha_chat`). Lanza [ApiError] con su motivo.
  Future<Map<String, dynamic>> guardar({void Function(double)? alProgreso}) async {
    guardando = true;
    notifyListeners();
    try {
      final elegidas = fotos.whereType<File>().toList();
      final r = exigirExito(await api.enviarConFotos(
        '/rutas/evaluar/$clienteId',
        campos: camposDelEnvio(),
        fotos: elegidas,
        nombres: [for (var i = 0; i < elegidas.length; i++) 'visita.jpg'],
        alProgreso: alProgreso,
      ));
      guardada = true;
      return r;
    } finally {
      guardando = false;
      notifyListeners();
    }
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
      descuentoAplicado = aTexto(r['msg']);
      notifyListeners();
      return null;
    } on ApiError catch (e) {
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

  /// Lo que quedó registrado en esta visita (un pedido o un cobro hecho en la web al volver a la app).
  Future<void> refrescarComprobantes() async {
    try {
      final d = exigirExito(await api.get('/rutas/evaluar/$clienteId/datos', query: {if (paradaId > 0) 'parada': '$paradaId'}));
      final antes = comprobantes.length;
      comprobantes = aListaDeMapas(d['comprobantes']);
      if (comprobantes.length > antes && resultado.isEmpty) {
        resultado = comprobantes.any((c) => aTexto(c['tipo']) == 'cobro') ? 'cobro' : 'otro';
      }
      notifyListeners();
    } on ApiError {
      // Se queda con los que ya tenía.
    }
  }

  void cambio() => notifyListeners();
}

/// «5,5 %», como la web (`pctTxt`).
String porcentaje(num v) {
  var t = ((v * 100).round() / 100).toString();
  if (t.endsWith('.0')) t = t.substring(0, t.length - 2);
  return '${t.replaceAll('.', ',')} %';
}
