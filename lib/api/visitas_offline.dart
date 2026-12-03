import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';

/// Resumen del paquete de ruta y clientes descargado para trabajar sin conexión.
class ResumenRutaOffline {
  const ResumenRutaOffline({
    required this.clientes,
    required this.paradasPreparadas,
    required this.tienePlantilla,
    required this.actualizadoEn,
    this.fechaRuta = '',
  });

  factory ResumenRutaOffline.fromJson(Map<String, dynamic> j) => ResumenRutaOffline(
        clientes: aInt(j['clientes']),
        paradasPreparadas: aInt(j['paradas_preparadas']),
        tienePlantilla: aBool(j['tiene_plantilla']),
        actualizadoEn: aTexto(j['actualizado_en']),
        fechaRuta: aTexto(j['fecha_ruta']),
      );

  final int clientes;
  final int paradasPreparadas;
  final bool tienePlantilla;
  final String actualizadoEn;
  final String fechaRuta;

  Map<String, dynamic> toJson() => {
        'clientes': clientes,
        'paradas_preparadas': paradasPreparadas,
        'tiene_plantilla': tienePlantilla,
        'actualizado_en': actualizadoEn,
        'fecha_ruta': fechaRuta,
      };
}

/// Caché dedicada para usar «Mis clientes», la ruta del día, la ruta asignada y la evaluación de visitas 100 % sin
/// internet (Fase 3 offline). Nunca toca `dart:io` en el camino síncrono previo a `Api.get` mientras carga la UI.
class VisitasOffline {
  VisitasOffline._();

  static final VisitasOffline instancia = VisitasOffline._();

  @visibleForTesting
  static Directory? carpetaDePrueba;

  final Map<int, List<Map<String, dynamic>>> _plantillasMem = {};
  final Map<int, Map<String, dynamic>> _carterasMem = {};
  final Map<String, Map<String, dynamic>> _datosEvalMem = {};
  final Map<int, ResumenRutaOffline> _resumenMem = {};
  final Set<int> _precalentando = {};

  static String _claveEval(int uid, int clienteId) => '$uid:$clienteId';

  ResumenRutaOffline? resumenEnMemoria(int uid) => _resumenMem[uid];

  Future<Directory?> _baseDir() async {
    try {
      final base = carpetaDePrueba?.path ?? '${(await getApplicationSupportDirectory()).path}/visitas_offline';
      final dir = Directory(base);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _leerJsonArchivo(File f) async {
    try {
      if (!await f.exists()) return null;
      final d = jsonDecode(await f.readAsString());
      return d is Map<String, dynamic> ? d : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _escribirJsonArchivo(File f, Map<String, dynamic> datos) async {
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(datos), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<ResumenRutaOffline?> cargarResumen(int uid) async {
    if (uid <= 0) return null;
    final enMem = _resumenMem[uid];
    if (enMem != null) return enMem;
    final dir = await _baseDir();
    if (dir == null) return null;
    final d = await _leerJsonArchivo(File('${dir.path}/u${uid}_resumen.json'));
    if (d == null) return null;
    final r = ResumenRutaOffline.fromJson(d);
    _resumenMem[uid] = r;
    return r;
  }

  /// Guarda la plantilla maestra y los datos frescos de `/rutas/evaluar/{cliente}/datos` para poder visitar al
  /// cliente sin red, o sintetizar la visita de cualquier otro cliente con la plantilla guardada.
  Future<void> aprenderDeDatos(int uid, int clienteId, Map<String, dynamic> datos) async {
    if (uid <= 0 || clienteId <= 0 || datos['_offline'] == true) return;
    final limpio = Map<String, dynamic>.from(datos)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen')
      ..remove('_sintetizado');
    final plantilla = aListaDeMapas(limpio['plantilla']);
    _datosEvalMem[_claveEval(uid, clienteId)] = limpio;
    if (plantilla.isNotEmpty) _plantillasMem[uid] = plantilla;
    final dir = await _baseDir();
    if (dir == null) return;
    await _escribirJsonArchivo(File('${dir.path}/u${uid}_eval_$clienteId.json'), limpio);
    if (plantilla.isNotEmpty) {
      await _escribirJsonArchivo(File('${dir.path}/u${uid}_plantilla.json'), {
        'plantilla': plantilla,
        'moneda': aTexto(limpio['moneda']),
        'radio_metros': aInt(limpio['radio_metros']),
        'max_fotos': aInt(limpio['max_fotos']),
        'actualizado_en': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Guarda la cartera local de clientes. Si [completa] es false, no pisa una descarga completa previa con más filas.
  Future<void> guardarCartera(
    int uid,
    List<Map<String, dynamic>> clientes, {
    Map<String, dynamic>? conteos,
    double? deudaTotal,
    bool completa = false,
  }) async {
    if (uid <= 0) return;
    final previa = _carterasMem[uid];
    if (!completa && previa != null && aBool(previa['completa'])) {
      final anteriores = aListaDeMapas(previa['clientes']);
      if (anteriores.length >= clientes.length && clientes.isNotEmpty) return;
    }
    final ahora = DateTime.now().toIso8601String();
    final paquete = <String, dynamic>{
      'actualizado_en': ahora,
      'completa': completa,
      'clientes': clientes,
      if (conteos != null) 'conteos': conteos,
      if (deudaTotal != null) 'deuda_total': deudaTotal,
    };
    _carterasMem[uid] = paquete;
    final dir = await _baseDir();
    if (dir != null) await _escribirJsonArchivo(File('${dir.path}/u${uid}_cartera.json'), paquete);
  }

  /// Consulta, filtra y busca clientes guardados localmente cuando no hay conexión.
  Future<Map<String, dynamic>?> consultarClientesLocal(
    int uid, {
    String filtro = 'todos',
    String sinVisita = '',
    String buscar = '',
    int pagina = 1,
    int porPagina = 40,
    int diasAlerta = 15,
  }) async {
    if (uid <= 0) return null;
    var paquete = _carterasMem[uid];
    if (paquete == null) {
      final dir = await _baseDir();
      if (dir == null) return null;
      paquete = await _leerJsonArchivo(File('${dir.path}/u${uid}_cartera.json'));
      if (paquete == null) return null;
      _carterasMem[uid] = paquete;
    }
    final todos = aListaDeMapas(paquete['clientes']);
    final q = _llana(buscar);
    final hoyDias = diasAlerta;

    bool coincideBusqueda(Map<String, dynamic> c) {
      if (q.isEmpty) return true;
      final campos = [
        aTexto(c['nombre']),
        aTexto(c['mobile']),
        aTexto(c['direccion']),
        aTexto(c['ciudad']),
        aTexto(c['rif']),
        aTexto(c['tax_number']),
        aTexto(c['ci']),
        aTexto(c['factura_vencida']),
      ];
      return campos.any((x) => _llana(x).contains(q));
    }

    bool coincideSinVisita(Map<String, dynamic> c, String sv) {
      if (sv.isEmpty) return true;
      final uv = aTexto(c['ultima_visita']).trim();
      if (sv == 'nunca') return uv.isEmpty;
      if (uv.isEmpty) return false;
      final dias = c['dias_sin_visitar'] == null ? null : aInt(c['dias_sin_visitar']);
      if (dias == null) return false;
      return switch (sv) {
        'mas_1_mes' => dias >= 30,
        'mas_3_meses' => dias >= 90,
        'mas_6_meses' => dias >= 180,
        _ => true,
      };
    }

    bool coincideFiltro(Map<String, dynamic> c, String f) {
      final deuda = aNum(c['deuda']);
      final conDeuda = aBool(c['con_deuda']) || deuda > 0.01;
      final dv = aInt(c['dias_vencidos']);
      final dias = c['dias_sin_visitar'] == null ? null : aInt(c['dias_sin_visitar']);
      return switch (f) {
        'asignados' => aBool(c['asignado']),
        'con_deuda' => conDeuda,
        'sin_deuda' => !conDeuda,
        'visitados' => dias != null && dias <= 7,
        'pendientes' => aBool(c['pendiente']),
        'sin_expediente' => aBool(c['expediente_disponible']) && !aBool(c['expediente_completo']),
        'por_vencer' => conDeuda && dv == 0 && (aInt(c['dias_por_vencer']) > 0 || c['por_vencer'] == true),
        'vencidos_1' => conDeuda && dv >= 1,
        'vencidos_5' => conDeuda && dv == 5,
        'vencidos_15' => conDeuda && dv == 15,
        'vencidos_30' => conDeuda && dv >= 30,
        'vencidos_60' => conDeuda && dv >= 60,
        'vencidos_90' => conDeuda && dv >= 90,
        'vencidos_120' => conDeuda && dv >= 120,
        _ => true,
      };
    }

    final buscados = [for (final c in todos) if (coincideBusqueda(c)) c];
    final conFiltro = [for (final c in buscados) if (coincideFiltro(c, filtro) && coincideSinVisita(c, sinVisita)) c];

    // Conteos coherentes con los filtros actuales.
    final conteos = <String, int>{};
    for (final clave in const [
      'todos',
      'asignados',
      'con_deuda',
      'sin_deuda',
      'visitados',
      'pendientes',
      'sin_expediente',
      'por_vencer',
      'vencidos_1',
      'vencidos_5',
      'vencidos_15',
      'vencidos_30',
      'vencidos_60',
      'vencidos_90',
      'vencidos_120',
    ]) {
      conteos[clave] = buscados.where((c) => coincideFiltro(c, clave) && coincideSinVisita(c, sinVisita)).length;
    }
    final conteosSv = <String, int>{};
    for (final sv in const ['mas_1_mes', 'mas_3_meses', 'mas_6_meses', 'nunca']) {
      conteosSv[sv] = buscados.where((c) => coincideFiltro(c, filtro) && coincideSinVisita(c, sv)).length;
    }
    final conteosFinal = <String, dynamic>{...conteos, 'sin_visita': conteosSv};

    final pag = pagina < 1 ? 1 : pagina;
    final inicio = (pag - 1) * porPagina;
    final fin = (inicio + porPagina) > conFiltro.length ? conFiltro.length : (inicio + porPagina);
    final slice = inicio >= conFiltro.length ? const <Map<String, dynamic>>[] : conFiltro.sublist(inicio, fin);
    final deudaTotal = filtro == 'con_deuda'
        ? conFiltro.fold<double>(0, (acc, c) => acc + aNum(c['deuda']))
        : null;

    return {
      'success': true,
      'clientes': slice,
      'total': conFiltro.length,
      'pagina': pag,
      'por_pagina': porPagina,
      'hay_mas': fin < conFiltro.length,
      'deuda_total': deudaTotal,
      'conteos': conteosFinal,
      'dias_alerta': hoyDias,
      '_offline': true,
      '_offline_en': aTexto(paquete['actualizado_en']),
    };
  }

  /// Obtiene los datos de evaluación de un cliente offline:
  /// 1) De su snapshot individual descargado; o
  /// 2) Sintetizado con la plantilla maestra + datos del cliente en cartera o [clienteRespaldo].
  Future<Map<String, dynamic>?> obtenerDatosEvaluacion(
    int uid,
    int clienteId, {
    int paradaId = 0,
    int rutaId = 0,
    Map<String, dynamic>? clienteRespaldo,
  }) async {
    if (uid <= 0 || clienteId <= 0) return null;
    final dir = await _baseDir();

    // 1. Snapshot individual previo.
    final k = _claveEval(uid, clienteId);
    var ind = _datosEvalMem[k] ?? (dir == null ? null : await _leerJsonArchivo(File('${dir.path}/u${uid}_eval_$clienteId.json')));
    if (ind != null && aListaDeMapas(ind['plantilla']).isNotEmpty) {
      _datosEvalMem[k] = ind;
      final copia = Map<String, dynamic>.from(ind)..['_offline'] = true;
      if (paradaId > 0 && aInt(copia['parada_id']) <= 0) copia['parada_id'] = paradaId;
      if (rutaId > 0 && aInt(copia['parada_ruta_id']) <= 0) copia['parada_ruta_id'] = rutaId;
      return copia;
    }

    // 2. Plantilla maestra + cliente (de cartera descargada o clienteRespaldo).
    var plantilla = _plantillasMem[uid];
    var moneda = '\$';
    var radio = 500;
    var maxFotos = 4;
    final metaPlantilla = dir == null ? null : await _leerJsonArchivo(File('${dir.path}/u${uid}_plantilla.json'));
    if (metaPlantilla != null) {
      final listaP = aListaDeMapas(metaPlantilla['plantilla']);
      if (listaP.isNotEmpty) {
        plantilla ??= listaP;
        _plantillasMem[uid] ??= listaP;
      }
      if (aTexto(metaPlantilla['moneda']).isNotEmpty) moneda = aTexto(metaPlantilla['moneda']);
      if (aInt(metaPlantilla['radio_metros']) > 0) radio = aInt(metaPlantilla['radio_metros']);
      if (aInt(metaPlantilla['max_fotos']) > 0) maxFotos = aInt(metaPlantilla['max_fotos']);
    }
    if (plantilla == null || plantilla.isEmpty) return null;

    var cli = <String, dynamic>{...?clienteRespaldo};
    var cartera = _carterasMem[uid] ?? (dir == null ? null : await _leerJsonArchivo(File('${dir.path}/u${uid}_cartera.json')));
    if (cartera != null) {
      _carterasMem[uid] = cartera;
      final encontrado = aListaDeMapas(cartera['clientes']).where((x) => aInt(x['id']) == clienteId).firstOrNull;
      if (encontrado != null) cli = {...encontrado, ...cli};
    }

    final pos = aTexto(cli['position']);
    return {
      'success': 1,
      '_offline': true,
      '_sintetizado': true,
      'moneda': moneda,
      'radio_metros': radio,
      'max_fotos': maxFotos,
      'parada_id': paradaId,
      'parada_ruta_id': rutaId,
      'plantilla': plantilla,
      'facturas_vencidas': const <Map<String, dynamic>>[],
      'comprobantes': const <Map<String, dynamic>>[],
      'cliente': {
        'id': clienteId,
        'nombre': aTexto(cli['nombre']).isEmpty ? 'Cliente #$clienteId' : aTexto(cli['nombre']),
        'ci': aTexto(cli['rif']).isNotEmpty ? aTexto(cli['rif']) : aTexto(cli['ci']),
        'mobile': aTexto(cli['mobile']).isNotEmpty ? aTexto(cli['mobile']) : aTexto(cli['telefono']),
        'direccion': aTexto(cli['direccion']),
        'position': pos,
        'tiene_ubicacion': aBool(cli['tiene_ubicacion']) || pos.contains(','),
        'tiene_entrega': cli.containsKey('pendiente_entrega') ? !aBool(cli['pendiente_entrega']) : false,
        'pendiente_entrega': aBool(cli['pendiente_entrega']),
      },
    };
  }

  /// Descarga completa de ruta de hoy, ruta asignada, cartera paginada de clientes y plantillas/datos de evaluación
  /// para trabajar 100 % sin señal en la calle.
  Future<ResumenRutaOffline> prepararRutaOffline(
    Api api, {
    required int usuarioId,
    int vendedorId = 0,
    void Function(String etapa, int actual, int total)? alProgreso,
    bool Function()? cancelado,
  }) async {
    alProgreso?.call('Descargando ruta del día…', 0, 1);
    final inicio = exigirExito(await api.get('/rutas/chat/inicio'));
    final hoy = aTexto(inicio['hoy']);
    if (cancelado?.call() ?? false) throw const _Cancelado();

    final miRuta = exigirExito(await api.get('/rutas/chat/mi-ruta', query: {
      'fecha': hoy,
      if (vendedorId > 0) 'vendedor_id': '$vendedorId',
    }));
    if (cancelado?.call() ?? false) throw const _Cancelado();

    final asignada = exigirExito(await api.get('/rutas/chat/ruta-asignada', query: {
      if (vendedorId > 0) 'vendedor_id': '$vendedorId',
    }));
    if (cancelado?.call() ?? false) throw const _Cancelado();

    // Cartera paginada (filtro = todos).
    final todosClientes = <Map<String, dynamic>>[];
    Map<String, dynamic>? conteos;
    double? deudaTotal;
    var pag = 1;
    var hayMas = true;
    while (hayMas && pag <= 25) {
      if (cancelado?.call() ?? false) throw const _Cancelado();
      alProgreso?.call('Descargando cartera de clientes (pág. $pag)…', pag, pag + (hayMas ? 1 : 0));
      final r = exigirExito(await api.get('/rutas/chat/mis-clientes', query: {
        'filtro': 'todos',
        'pagina': '$pag',
        if (vendedorId > 0) 'vendedor_id': '$vendedorId',
      }));
      todosClientes.addAll(aListaDeMapas(r['clientes']));
      if (r['conteos'] is Map) conteos = aMapa(r['conteos']);
      if (r['deuda_total'] != null) deudaTotal = aNum(r['deuda_total']);
      hayMas = aBool(r['hay_mas']);
      pag++;
    }
    await guardarCartera(usuarioId, todosClientes, conteos: conteos, deudaTotal: deudaTotal, completa: true);

    // Recolecta pares (contact_id, parada_id) únicos: ruta de hoy + paradas vencidas/hoy de asignada.
    final destinos = <int, int>{};
    for (final p in aListaDeMapas(aMapa(miRuta['ruta'])['paradas'])) {
      final cid = aInt(p['contact_id']);
      if (cid > 0) destinos.putIfAbsent(cid, () => aInt(p['id']));
    }
    for (final rutaA in aListaDeMapas(asignada['rutas'])) {
      for (final c in aListaDeMapas(rutaA['clientes'])) {
        final cid = aInt(c['contact_id']);
        final ciclo = aTexto(c['ciclo']);
        if (cid > 0 && (ciclo == 'vencido' || ciclo == 'hoy') && destinos.length < 40) {
          destinos.putIfAbsent(cid, () => aInt(c['id']));
        }
      }
    }
    // Garantiza al menos una petición para aprender la plantilla de evaluación.
    if (destinos.isEmpty && todosClientes.isNotEmpty) {
      final cid = aInt(todosClientes.first['id']);
      if (cid > 0) destinos[cid] = 0;
    }

    final lista = destinos.entries.take(40).toList();
    var hechos = 0;
    var preparados = 0;
    final pendientes = Queue<MapEntry<int, int>>.from(lista);
    Future<void> worker() async {
      while (pendientes.isNotEmpty) {
        if (cancelado?.call() ?? false) return;
        final item = pendientes.removeFirst();
        try {
          final d = exigirExito(await api.get(
            '/rutas/evaluar/${item.key}/datos',
            query: {if (item.value > 0) 'parada': '${item.value}'},
          ));
          await aprenderDeDatos(usuarioId, item.key, d);
          preparados++;
        } catch (_) {}
        hechos++;
        alProgreso?.call('Preparando formularios y facturas vencidas…', hechos, lista.length);
      }
    }

    if (lista.isNotEmpty) {
      alProgreso?.call('Preparando formularios y facturas vencidas…', 0, lista.length);
      await Future.wait([for (var i = 0; i < 3; i++) worker()]);
    }
    if (cancelado?.call() ?? false) throw const _Cancelado();

    final resumen = ResumenRutaOffline(
      clientes: todosClientes.length,
      paradasPreparadas: preparados,
      tienePlantilla: (_plantillasMem[usuarioId]?.isNotEmpty ?? false),
      actualizadoEn: DateTime.now().toIso8601String(),
      fechaRuta: hoy,
    );
    _resumenMem[usuarioId] = resumen;
    final dir = await _baseDir();
    if (dir != null) await _escribirJsonArchivo(File('${dir.path}/u${usuarioId}_resumen.json'), resumen.toJson());
    return resumen;
  }

  /// Pre-calentamiento silencioso en segundo plano de las paradas pendientes de hoy cuando hay señal.
  Future<void> precalentarParadasDeHoy(Api api, {required int usuarioId, required List<Map<String, dynamic>> paradas}) async {
    if (usuarioId <= 0 || paradas.isEmpty || _precalentando.contains(usuarioId)) return;
    _precalentando.add(usuarioId);
    try {
      var n = 0;
      for (final p in paradas) {
        if (n >= 12) break;
        if (aTexto(p['estado']) != 'pendiente') continue;
        final cid = aInt(p['contact_id']);
        final pid = aInt(p['id']);
        if (cid <= 0) continue;
        if (_datosEvalMem.containsKey(_claveEval(usuarioId, cid))) continue;
        n++;
        try {
          final d = exigirExito(await api.get('/rutas/evaluar/$cid/datos', query: {if (pid > 0) 'parada': '$pid'}));
          await aprenderDeDatos(usuarioId, cid, d);
        } on ApiError catch (e) {
          if (e.sinRed) return;
        } catch (_) {}
      }
    } finally {
      _precalentando.remove(usuarioId);
    }
  }

  Future<void> borrarTodo() async {
    _plantillasMem.clear();
    _carterasMem.clear();
    _datosEvalMem.clear();
    _resumenMem.clear();
    try {
      final dir = await _baseDir();
      if (dir != null && await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    carpetaDePrueba = null;
    instancia._plantillasMem.clear();
    instancia._carterasMem.clear();
    instancia._datosEvalMem.clear();
    instancia._resumenMem.clear();
    instancia._precalentando.clear();
  }

  static String _llana(String s) {
    var out = s.trim().toLowerCase();
    const mapa = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n'};
    mapa.forEach((k, v) => out = out.replaceAll(k, v));
    return out;
  }
}

class _Cancelado implements Exception {
  const _Cancelado();
}

/// Una visita completada sin señal esperando subir automáticamente al volver internet.
class VisitaPendiente {
  VisitaPendiente({
    required this.clave,
    required this.usuarioId,
    required this.clienteId,
    required this.clienteNombre,
    required this.paradaId,
    required this.rutaId,
    required this.conv,
    required this.tipo,
    required this.resultado,
    required this.nota,
    required this.fechaVisita,
    this.horaLlegada,
    required this.timestampMs,
    this.relojSello,
    this.horaVerificada = false,
    this.llegadaPendiente = false,
    List<Map<String, dynamic>>? obsFacturasPendientes,
    this.descuentoPendiente,
    required this.campos,
    required this.fotos,
    this.intentos = 0,
    this.ultimoError,
  }) : obsFacturasPendientes = obsFacturasPendientes ?? [];

  factory VisitaPendiente.fromJson(Map<String, dynamic> j) => VisitaPendiente(
        clave: aTexto(j['clave']),
        usuarioId: aInt(j['usuario_id']),
        clienteId: aInt(j['cliente_id']),
        clienteNombre: aTexto(j['cliente_nombre']),
        paradaId: aInt(j['parada_id']),
        rutaId: aInt(j['ruta_id']),
        conv: aInt(j['conv']),
        tipo: aTexto(j['tipo']),
        resultado: aTexto(j['resultado']),
        nota: aTexto(j['nota']),
        fechaVisita: aTexto(j['fecha_visita']),
        horaLlegada: aTexto(j['hora_llegada']).isEmpty ? null : aTexto(j['hora_llegada']),
        timestampMs: aInt(j['timestamp_ms']),
        relojSello: aTexto(j['reloj_sello']).isEmpty ? null : aTexto(j['reloj_sello']),
        horaVerificada: aBool(j['hora_verificada']),
        llegadaPendiente: aBool(j['llegada_pendiente']),
        obsFacturasPendientes: [for (final x in aListaDeMapas(j['obs_facturas_pendientes'])) Map<String, dynamic>.from(x)],
        descuentoPendiente: j['descuento_pendiente'] is Map ? Map<String, dynamic>.from(aMapa(j['descuento_pendiente'])) : null,
        campos: {for (final e in aMapa(j['campos']).entries) e.key: aTexto(e.value)},
        fotos: [for (final f in (j['fotos'] is List ? j['fotos'] as List : const [])) if (aTexto(f).isNotEmpty) aTexto(f)],
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final String clave;
  final int usuarioId;
  final int clienteId;
  final String clienteNombre;
  final int paradaId;
  final int rutaId;
  final int conv;
  final String tipo;
  final String resultado;
  final String nota;

  /// Hora exacta en que se guardó la visita en campo (`YYYY-MM-DD HH:mm:ss`).
  final String fechaVisita;
  final String? horaLlegada;
  final int timestampMs;
  final String? relojSello;
  final bool horaVerificada;
  bool llegadaPendiente;
  final List<Map<String, dynamic>> obsFacturasPendientes;
  Map<String, dynamic>? descuentoPendiente;
  final Map<String, String> campos;
  final List<String> fotos;
  int intentos;
  String? ultimoError;

  String get horaCorta => fechaVisita.length >= 16 ? fechaVisita.substring(11, 16) : fechaVisita;

  Map<String, dynamic> toJson() => {
        'clave': clave,
        'usuario_id': usuarioId,
        'cliente_id': clienteId,
        'cliente_nombre': clienteNombre,
        'parada_id': paradaId,
        'ruta_id': rutaId,
        'conv': conv,
        'tipo': tipo,
        'resultado': resultado,
        'nota': nota,
        'fecha_visita': fechaVisita,
        if (horaLlegada != null) 'hora_llegada': horaLlegada,
        'timestamp_ms': timestampMs,
        if (relojSello != null) 'reloj_sello': relojSello,
        'hora_verificada': horaVerificada,
        'llegada_pendiente': llegadaPendiente,
        'obs_facturas_pendientes': obsFacturasPendientes,
        if (descuentoPendiente != null) 'descuento_pendiente': descuentoPendiente,
        'campos': campos,
        'fotos': fotos,
        'intentos': intentos,
        if (ultimoError != null) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de visitas guardadas sin señal. Conserva sus fotos copiadas y su hora exacta, y sube en orden
/// cronológico al volver el internet (con `clave_offline` idempotente en el servidor).
class ColaVisitasOffline {
  ColaVisitasOffline._();

  static final ColaVisitasOffline instancia = ColaVisitasOffline._();

  static String claveBandera(int uid) => 'u${uid}_hay_visitas_cola';

  final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  final Map<int, List<VisitaPendiente>> _colaMem = {};
  final Set<int> _cargadas = {};
  Future<int>? _syncEnCurso;

  /// Bandera ligera en memoria para evitar lecturas innecesarias a disco cuando la cola está vacía.
  bool puedeHaberPendientes = false;

  Future<Directory> _colaDir() async {
    final base = VisitasOffline.carpetaDePrueba?.path ?? '${(await getApplicationSupportDirectory()).path}/visitas_offline';
    final dir = Directory('$base/cola');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Lectura síncrona de las pendientes ya cargadas en memoria (para pintar banners e insignias sin `FutureBuilder`).
  List<VisitaPendiente> pendientesDe(int usuarioId) {
    final l = _colaMem[usuarioId];
    return l == null ? const [] : List<VisitaPendiente>.unmodifiable(l);
  }

  VisitaPendiente? pendienteParaParadaOCliente(int usuarioId, {int paradaId = 0, int clienteId = 0}) {
    final l = _colaMem[usuarioId];
    if (l == null || l.isEmpty) return null;
    if (paradaId > 0) {
      final p = l.where((v) => v.paradaId == paradaId).firstOrNull;
      if (p != null) return p;
    }
    if (clienteId > 0) return l.where((v) => v.clienteId == clienteId).firstOrNull;
    return null;
  }

  Future<List<VisitaPendiente>> cargar(int usuarioId, {AlmacenLocal? local}) async {
    if (usuarioId <= 0) return const [];
    if (_cargadas.contains(usuarioId)) return pendientesDe(usuarioId);
    if (local != null && !puedeHaberPendientes) {
      final flag = await local.leer(claveBandera(usuarioId));
      if (flag != '1') {
        _cargadas.add(usuarioId);
        _colaMem[usuarioId] = [];
        return const [];
      }
      puedeHaberPendientes = true;
    }
    final dir = await _colaDir();
    final lista = <VisitaPendiente>[];
    if (await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final v = VisitaPendiente.fromJson(j);
            if (v.usuarioId == usuarioId && v.clave.isNotEmpty) lista.add(v);
          }
        } catch (_) {}
      }
    }
    lista.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _colaMem[usuarioId] = lista;
    _cargadas.add(usuarioId);
    if (lista.isNotEmpty) puedeHaberPendientes = true;
    await _sincronizarBandera(usuarioId, local);
    return pendientesDe(usuarioId);
  }

  /// Guarda una nueva visita en cola copiando sus fotos dentro de `visitas_offline/cola/`.
  Future<VisitaPendiente> encolar({
    required int usuarioId,
    required int clienteId,
    required String clienteNombre,
    required int paradaId,
    required int rutaId,
    required int conv,
    required String tipo,
    required String resultado,
    required String nota,
    required String fechaVisita,
    String? horaLlegada,
    required int timestampMs,
    String? relojSello,
    bool horaVerificada = false,
    bool llegadaPendiente = false,
    List<Map<String, dynamic>> obsFacturasPendientes = const [],
    Map<String, dynamic>? descuentoPendiente,
    required Map<String, String> campos,
    required List<File> fotos,
    AlmacenLocal? local,
  }) async {
    final clave = nuevoUuid();
    final dir = await _colaDir();
    final rutasFotos = <String>[];
    for (var i = 0; i < fotos.length; i++) {
      final orig = fotos[i];
      if (!await orig.exists()) continue;
      final destino = '${dir.path}/${clave}_$i.jpg';
      try {
        await orig.copy(destino);
        rutasFotos.add(destino);
      } catch (_) {
        rutasFotos.add(orig.path);
      }
    }
    final pendiente = VisitaPendiente(
      clave: clave,
      usuarioId: usuarioId,
      clienteId: clienteId,
      clienteNombre: clienteNombre,
      paradaId: paradaId,
      rutaId: rutaId,
      conv: conv,
      tipo: tipo,
      resultado: resultado,
      nota: nota,
      fechaVisita: fechaVisita,
      horaLlegada: horaLlegada,
      timestampMs: timestampMs,
      relojSello: relojSello,
      horaVerificada: horaVerificada,
      llegadaPendiente: llegadaPendiente,
      obsFacturasPendientes: [for (final o in obsFacturasPendientes) Map<String, dynamic>.from(o)],
      descuentoPendiente: descuentoPendiente == null ? null : Map<String, dynamic>.from(descuentoPendiente),
      campos: Map<String, String>.from(campos),
      fotos: rutasFotos,
    );
    await _escribirItem(dir, pendiente);
    final actual = _colaMem.putIfAbsent(usuarioId, () => []);
    actual.add(pendiente);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargadas.add(usuarioId);
    puedeHaberPendientes = true;
    await local?.guardar(claveBandera(usuarioId), '1');
    cambios.value++;
    return pendiente;
  }

  /// Intenta subir las visitas en cola de [usuarioId] en orden cronológico. Devuelve cuántas se subieron.
  Future<int> sincronizar(Api api, int usuarioId, {AlmacenLocal? local}) {
    if (_syncEnCurso != null) return _syncEnCurso!;
    final futuro = _sincronizarInterno(api, usuarioId, local: local);
    _syncEnCurso = futuro.whenComplete(() => _syncEnCurso = null);
    return _syncEnCurso!;
  }

  Future<int> _sincronizarInterno(Api api, int usuarioId, {AlmacenLocal? local}) async {
    if (usuarioId <= 0) return 0;
    final lista = await cargar(usuarioId, local: local);
    if (lista.isEmpty) return 0;
    final dir = await _colaDir();
    var subidas = 0;

    for (final p in lista) {
      try {
        // 1. Llegada pendiente (con su hora original).
        if (p.llegadaPendiente && p.rutaId > 0 && p.paradaId > 0) {
          try {
            await api.post('/rutas/planificadas/${p.rutaId}/clientes/${p.paradaId}/llegada', {
              'hora_llegada': p.horaLlegada ?? p.fechaVisita,
            });
            p.llegadaPendiente = false;
            await _escribirItem(dir, p);
          } on ApiError catch (e) {
            if (_esFalloTransitorio(e)) {
              p.ultimoError = e.avisoCorto;
              break;
            }
            p.llegadaPendiente = false;
            await _escribirItem(dir, p);
          }
        }

        // 2. Descuento especial de gerente pendiente.
        if (p.descuentoPendiente != null) {
          final dp = p.descuentoPendiente!;
          try {
            await api.post('/rutas/evaluar/${p.clienteId}/descuento-especial', {
              'aplica': aTexto(dp['aplica']),
              'contado': aTexto(dp['contado']),
              'credito': aTexto(dp['credito']),
            });
            p.descuentoPendiente = null;
            await _escribirItem(dir, p);
          } on ApiError catch (e) {
            if (_esFalloTransitorio(e)) {
              p.ultimoError = e.avisoCorto;
              break;
            }
            p.descuentoPendiente = null;
            await _escribirItem(dir, p);
          }
        }

        // 3. Observaciones de facturas vencidas anotadas sin señal.
        for (final obs in p.obsFacturasPendientes) {
          if (aInt(obs['id_servidor']) > 0) continue;
          final fid = aInt(obs['factura_id']);
          final txt = aTexto(obs['texto']);
          if (fid <= 0 || txt.isEmpty) continue;
          final r = exigirExito(await api.post('/rutas/evaluar/${p.clienteId}/factura/$fid/observacion', {
            'observacion': txt,
          }));
          obs['id_servidor'] = aInt(r['nueva']);
          await _escribirItem(dir, p);
        }

        // 4. Armar campos finales + obs_factura + hora real + clave idempotente.
        final campos = Map<String, String>.from(p.campos);
        var nextObs = 0;
        while (campos.containsKey('obs_factura[$nextObs]')) {
          nextObs++;
        }
        for (final obs in p.obsFacturasPendientes) {
          final idSrv = aInt(obs['id_servidor']);
          if (idSrv > 0) campos['obs_factura[${nextObs++}]'] = '$idSrv';
        }
        campos['clave_offline'] = p.clave;
        campos['fecha_visita'] = p.fechaVisita;
        if (p.horaLlegada != null && p.horaLlegada!.isNotEmpty) {
          campos['hora_llegada'] = p.horaLlegada!;
        }
        if (p.relojSello != null && p.relojSello!.isNotEmpty) {
          campos['reloj_sello'] = p.relojSello!;
        }

        final archivos = [
          for (final ruta in p.fotos)
            if (ruta.isNotEmpty && File(ruta).existsSync()) File(ruta),
        ];

        exigirExito(await api.enviarConFotos(
          '/rutas/evaluar/${p.clienteId}',
          campos: campos,
          fotos: archivos,
          nombres: [for (var i = 0; i < archivos.length; i++) 'visita.jpg'],
        ));

        await _borrarItem(dir, p);
        _colaMem[usuarioId]?.removeWhere((x) => x.clave == p.clave);
        subidas++;
        cambios.value++;
      } on ApiError catch (e) {
        p.ultimoError = e.sinRed ? e.avisoCorto : e.mensaje;
        if (_esFalloTransitorio(e)) {
          await _escribirItem(dir, p);
          cambios.value++;
          break;
        }
        p.intentos++;
        await _escribirItem(dir, p);
        cambios.value++;
      } catch (e) {
        p.ultimoError = '$e';
        await _escribirItem(dir, p);
        cambios.value++;
        break;
      }
    }

    await _sincronizarBandera(usuarioId, local);
    return subidas;
  }

  /// Descarta manualmente una visita en cola (p. ej. rechazada definitivamente por el servidor).
  Future<void> descartar(String clave, int usuarioId, {AlmacenLocal? local}) async {
    final l = _colaMem[usuarioId];
    final idx = l?.indexWhere((x) => x.clave == clave) ?? -1;
    final dir = await _colaDir();
    if (l != null && idx >= 0) {
      await _borrarItem(dir, l[idx]);
      l.removeAt(idx);
    } else {
      final f = File('${dir.path}/$clave.json');
      if (await f.exists()) {
        try {
          final v = VisitaPendiente.fromJson(aMapa(jsonDecode(await f.readAsString())));
          await _borrarItem(dir, v);
        } catch (_) {
          await f.delete();
        }
      }
    }
    await _sincronizarBandera(usuarioId, local);
    cambios.value++;
  }

  Future<void> borrarTodo({AlmacenLocal? local}) async {
    final ids = {..._colaMem.keys, ..._cargadas};
    _colaMem.clear();
    _cargadas.clear();
    puedeHaberPendientes = false;
    if (local != null) {
      for (final uid in ids) {
        await local.guardar(claveBandera(uid), '');
      }
    }
    try {
      final dir = await _colaDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
    cambios.value++;
  }

  static bool _esFalloTransitorio(ApiError e) => e.sinRed || e.status >= 500 || e.status == 429;

  Future<void> _escribirItem(Directory dir, VisitaPendiente p) async {
    try {
      final f = File('${dir.path}/${p.clave}.json');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(p.toJson()), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _borrarItem(Directory dir, VisitaPendiente p) async {
    try {
      final f = File('${dir.path}/${p.clave}.json');
      if (await f.exists()) await f.delete();
      for (final ruta in p.fotos) {
        if (ruta.startsWith(dir.path)) {
          final fp = File(ruta);
          if (await fp.exists()) await fp.delete();
        }
      }
    } catch (_) {}
  }

  Future<void> _sincronizarBandera(int usuarioId, AlmacenLocal? local) async {
    final quedan = (_colaMem[usuarioId]?.isNotEmpty ?? false);
    if (!quedan) {
      puedeHaberPendientes = _colaMem.values.any((l) => l.isNotEmpty);
      await local?.guardar(claveBandera(usuarioId), '');
    } else {
      puedeHaberPendientes = true;
      await local?.guardar(claveBandera(usuarioId), '1');
    }
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._colaMem.clear();
    instancia._cargadas.clear();
    instancia._syncEnCurso = null;
    instancia.puedeHaberPendientes = false;
  }
}
