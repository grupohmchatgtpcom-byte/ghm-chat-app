import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import '../ui/texto_con_formato.dart' show normalNombre;
import 'almacen_local.dart';
import 'api.dart';
import 'compresor_fotos_offline.dart';
import 'visitas_offline.dart';

/// Cobro registrado sin conexión que espera ser enviado a `/ajax/cobro` (`accion=guardar`).
class CobroPendiente {
  CobroPendiente({
    required this.usuarioId,
    required this.claveUuid,
    required this.conv,
    required this.timestampMs,
    required this.creadoEnIso,
    required this.clienteNombre,
    required this.clientes,
    required this.totalUsd,
    required this.metodo,
    this.divisa = '',
    required this.fecha,
    required this.facturasResumen,
    required this.campos,
    required this.fotosLocales,
    this.intentos = 0,
    this.ultimoError,
  });

  factory CobroPendiente.fromJson(Map<String, dynamic> j) => CobroPendiente(
        usuarioId: aInt(j['usuario_id']),
        claveUuid: aTexto(j['clave_uuid']),
        conv: aInt(j['conv']),
        timestampMs: aInt(j['timestamp_ms']),
        creadoEnIso: aTexto(j['creado_en_iso']),
        clienteNombre: aTexto(j['cliente_nombre']),
        clientes: [
          for (final x in aListaDeMapas(j['clientes']))
            if (aInt(x['id']) > 0) (id: aInt(x['id']), nombre: aTexto(x['nombre'])),
        ],
        totalUsd: aNum(j['total_usd']).toDouble(),
        metodo: aTexto(j['metodo']),
        divisa: aTexto(j['divisa']),
        fecha: aTexto(j['fecha']),
        facturasResumen: aTexto(j['facturas_resumen']),
        campos: {
          for (final e in aMapa(j['campos']).entries) e.key: aTexto(e.value),
        },
        fotosLocales: [
          if (j['fotos_locales'] is List)
            for (final p in j['fotos_locales'] as List)
              if (aTexto(p).isNotEmpty) aTexto(p),
        ],
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final int usuarioId;
  final String claveUuid;
  final int conv;
  final int timestampMs;
  final String creadoEnIso;
  final String clienteNombre;
  final List<({int id, String nombre})> clientes;
  final double totalUsd;
  final String metodo;
  final String divisa;
  final String fecha;
  final String facturasResumen;
  final Map<String, String> campos;
  final List<String> fotosLocales;
  int intentos;
  String? ultimoError;

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'clave_uuid': claveUuid,
        'conv': conv,
        'timestamp_ms': timestampMs,
        'creado_en_iso': creadoEnIso,
        'cliente_nombre': clienteNombre,
        'clientes': [
          for (final c in clientes) {'id': c.id, 'nombre': c.nombre},
        ],
        'total_usd': totalUsd,
        'metodo': metodo,
        'divisa': divisa,
        'fecha': fecha,
        'facturas_resumen': facturasResumen,
        'campos': campos,
        'fotos_locales': fotosLocales,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cartera offline de CxC2 (inicio, tasas de 7 días y facturas pendientes por cliente) para registrar cobros sin red.
class CobrosOffline {
  CobrosOffline._();

  static final CobrosOffline instancia = CobrosOffline._();

  @visibleForTesting
  static Directory? carpetaDePrueba;

  Directory? _dirResuelto;
  final Map<int, Map<String, dynamic>> _mem = {};
  final Set<int> _escritosEnPrueba = {};

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/cobros_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> preparar() async {
    await _baseDir();
  }

  bool get _discoListo => carpetaDePrueba != null || _dirResuelto != null;

  Future<Map<String, dynamic>?> _leerPaquete(int uid) async {
    if (uid <= 0) return null;
    final enMem = _mem[uid];
    if (enMem != null) return enMem;
    if (!_discoListo) return null;
    if (carpetaDePrueba != null && !_escritosEnPrueba.contains(uid)) return null;
    final dir = await _baseDir();
    if (dir == null) return null;
    final f = File('${dir.path}/u_$uid.json');
    if (!await f.exists()) return null;
    try {
      final dec = jsonDecode(await f.readAsString());
      if (dec is Map<String, dynamic>) {
        _mem[uid] = dec;
        return dec;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _guardarPaquete(int uid, Map<String, dynamic> paquete) async {
    if (uid <= 0) return;
    _mem[uid] = paquete;
    _escritosEnPrueba.add(uid);
    final dir = await _baseDir();
    if (dir == null) return;
    try {
      final f = File('${dir.path}/u_$uid.json');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(paquete), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Guarda el `inicio` cuando el usuario abre Cobros con red, aunque aún no haya corrido la sincronización completa.
  Future<void> guardarInicioSuelto(int uid, Map<String, dynamic> inicio) async {
    if (uid <= 0 || inicio.isEmpty) return;
    final previo = await _leerPaquete(uid) ?? <String, dynamic>{};
    final hoy = aTexto(inicio['hoy']);
    final tasasDias = Map<String, dynamic>.from(aMapa(previo['tasas_dias']));
    if (hoy.isNotEmpty && inicio['tasas'] is Map) {
      tasasDias[hoy] = inicio['tasas'];
    }
    final limpio = Map<String, dynamic>.from(inicio)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen');
    await _guardarPaquete(uid, {
      ...previo,
      'guardado_en': DateTime.now().toIso8601String(),
      'inicio': limpio,
      'tasas_dias': tasasDias,
      'clientes': aMapa(previo['clientes']),
    });
  }

  /// Guarda los datos de un cliente consultado online para aprovecharlos también sin conexión.
  Future<void> guardarClienteSuelto(int uid, int contactId, Map<String, dynamic> resp) async {
    if (uid <= 0 || contactId <= 0) return;
    final previo = await _leerPaquete(uid) ?? <String, dynamic>{};
    final clientes = Map<String, dynamic>.from(aMapa(previo['clientes']));
    final limpio = Map<String, dynamic>.from(resp)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen');
    clientes['$contactId'] = limpio;
    await _guardarPaquete(uid, {
      ...previo,
      'guardado_en': DateTime.now().toIso8601String(),
      'clientes': clientes,
    });
  }

  /// Descarga en lotes la cartera de cobros del usuario (inicio, mis_cobros, tasas de 7 días y facturas pendientes).
  Future<int> prepararCarteraOffline(
    Api api, {
    required int usuarioId,
    bool Function()? cancelado,
    void Function(int actual, int total)? alProgreso,
  }) async {
    if (usuarioId <= 0) return 0;
    final ini = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'inicio'}));
    if (cancelado?.call() == true) return 0;

    try {
      await api.get('/ajax/cobro', query: {'accion': 'mis_cobros'});
    } catch (_) {}
    if (cancelado?.call() == true) return 0;

    final recientes = aListaDeMapas(ini['recientes']);
    final ids = <int>[
      for (final c in recientes)
        if (aInt(c['id']) > 0) aInt(c['id']),
    ];
    final idsTope = ids.take(250).toList();
    final previo = await _leerPaquete(usuarioId) ?? <String, dynamic>{};
    final clientesMap = Map<String, dynamic>.from(aMapa(previo['clientes']));
    final tasasDias = Map<String, dynamic>.from(aMapa(previo['tasas_dias']));
    final hoy = aTexto(ini['hoy']);
    if (hoy.isNotEmpty && ini['tasas'] is Map) {
      tasasDias[hoy] = ini['tasas'];
    }

    var soportaCartera = true;
    var procesados = 0;
    for (var i = 0; i < idsTope.length; i += 25) {
      if (cancelado?.call() == true) break;
      final lote = idsTope.sublist(i, (i + 25).clamp(0, idsTope.length));
      if (soportaCartera) {
        try {
          final r = exigirExito(await api.get('/ajax/cobro', query: {
            'accion': 'cartera_offline',
            'ids': lote.join(','),
            if (i == 0) 'incluir_tasas': '1',
          }));
          if (r['tasas_dias'] is Map) {
            tasasDias.addAll(aMapa(r['tasas_dias']));
          }
          final llegados = aMapa(r['clientes']);
          clientesMap.addAll(llegados);
          procesados += lote.length;
          alProgreso?.call(procesados, idsTope.length);
          continue;
        } on ApiError catch (e) {
          if (e.sinRed) rethrow;
          soportaCartera = false;
        } catch (_) {
          soportaCartera = false;
        }
      }
      // Respaldo si el servidor aún no tiene `cartera_offline`: precarga los primeros 25 clientes uno por uno.
      final individuales = idsTope.take(25).toList();
      for (final cid in individuales) {
        if (cancelado?.call() == true) break;
        try {
          final rc = exigirExito(await api.get('/ajax/cobro', query: {
            'accion': 'cliente',
            'contact_id': '$cid',
            if (hoy.isNotEmpty) 'fecha': hoy,
          }));
          clientesMap['$cid'] = Map<String, dynamic>.from(rc)..remove('_offline');
          procesados++;
          alProgreso?.call(procesados, individuales.length);
        } on ApiError catch (e) {
          if (e.sinRed) rethrow;
        } catch (_) {}
      }
      break;
    }

    final inicioLimpio = Map<String, dynamic>.from(ini)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen');
    await _guardarPaquete(usuarioId, {
      'guardado_en': DateTime.now().toIso8601String(),
      'inicio': inicioLimpio,
      'tasas_dias': tasasDias,
      'clientes': clientesMap,
    });
    return clientesMap.length;
  }

  Future<Map<String, dynamic>?> leerInicio(int uid) async {
    final p = await _leerPaquete(uid);
    final ini = aMapa(p?['inicio']);
    if (ini.isEmpty) return null;
    return {
      ...ini,
      '_offline': true,
      '_offline_en': aTexto(p?['guardado_en']),
    };
  }

  Future<Map<String, dynamic>?> leerTasasDeFecha(int uid, String fecha) async {
    final p = await _leerPaquete(uid);
    if (p == null) return null;
    final dias = aMapa(p['tasas_dias']);
    if (dias[fecha] is Map) return aMapa(dias[fecha]);
    final ini = aMapa(p['inicio']);
    if (aTexto(ini['hoy']) == fecha && ini['tasas'] is Map) return aMapa(ini['tasas']);
    return ini['tasas'] is Map ? aMapa(ini['tasas']) : null;
  }

  Future<List<Map<String, dynamic>>> buscarClientesLocal(
    int uid,
    String q, {
    bool incluirRespaldoVisitas = true,
  }) async {
    final p = await _leerPaquete(uid);
    final ini = aMapa(p?['inicio']);
    final base = aListaDeMapas(ini['recientes']);
    final mapaCli = aMapa(p?['clientes']);
    final abonosCola = await ColaCobrosOffline.instancia.abonosEnCola(uid);
    final aguja = normalNombre(q.trim());
    final vistos = <int>{};
    final res = <Map<String, dynamic>>[];

    double abonoDeCliente(int id, Map<String, dynamic>? detalleGuardado) {
      var abono = abonosCola.porCliente[id] ?? 0.0;
      if (abono <= 0.004 && detalleGuardado != null && abonosCola.porFactura.isNotEmpty) {
        for (final f in aListaDeMapas(detalleGuardado['facturas'])) {
          final numF = aTexto(f['numero']).trim();
          if (numF.isNotEmpty) abono += abonosCola.porFactura[numF] ?? 0.0;
        }
      }
      return abono;
    }

    Map<String, dynamic> aplicarAbonoFila(Map<String, dynamic> c, {Map<String, dynamic>? detalleGuardado}) {
      final id = aInt(c['id']);
      final abono = abonoDeCliente(id, detalleGuardado ?? aMapa(mapaCli['$id']));
      if (abono <= 0.004) return c;
      final deudaOrig = aNum(c['deuda']);
      final aplicado = abono > deudaOrig ? deudaOrig : abono;
      final nuevaDeuda = ((deudaOrig - aplicado) * 100).roundToDouble() / 100;
      final nuevaRev = ((aNum(c['en_revision']) + abono) * 100).roundToDouble() / 100;
      return {
        ...c,
        'deuda': nuevaDeuda < 0 ? 0.0 : nuevaDeuda,
        'en_revision': nuevaRev,
        'en_cola_offline': (abono * 100).roundToDouble() / 100,
      };
    }

    bool coincide(Map<String, dynamic> c) {
      if (aguja.isEmpty) return true;
      final pajar = normalNombre('${c['nombre']} ${c['empresa']} ${c['rif']} ${c['telefono']}');
      return pajar.contains(aguja);
    }

    for (final c in base) {
      final id = aInt(c['id']);
      if (id <= 0 || !coincide(c)) continue;
      vistos.add(id);
      res.add(aplicarAbonoFila(c));
      if (res.length >= 40) return res;
    }

    // También incluye clientes sueltos guardados en el paquete de cobros aunque no estuvieran en `recientes`.
    for (final entrada in mapaCli.entries) {
      final id = int.tryParse(entrada.key) ?? 0;
      if (id <= 0 || vistos.contains(id)) continue;
      final d = aMapa(entrada.value);
      final fila = aplicarAbonoFila(<String, dynamic>{
        'id': id,
        'nombre': aTexto(d['nombre']),
        'empresa': aTexto(d['empresa']).isNotEmpty ? aTexto(d['empresa']) : aTexto(d['nombre']),
        'rif': aTexto(d['rif']),
        'telefono': aTexto(d['telefono']),
        'deuda': aNum(d['deuda']),
        'en_revision': aNum(d['en_revision']),
        'vendedor': aTexto(d['vendedor']),
        'reciente': false,
      }, detalleGuardado: d);
      if (!coincide(fila)) continue;
      vistos.add(id);
      res.add(fila);
      if (res.length >= 40) return res;
    }

    // Complemento con la cartera general descargada en VisitasOffline (sin recursión mutua).
    if (incluirRespaldoVisitas) {
      try {
        final vis = await VisitasOffline.instancia.consultarClientesLocal(
          uid,
          buscar: q.trim(),
          pagina: 1,
          porPagina: 25,
          incluirRespaldoExterno: false,
        );
        if (vis != null) {
          for (final cv in aListaDeMapas(vis['clientes'])) {
            final id = aInt(cv['id']);
            if (id <= 0 || vistos.contains(id)) continue;
            vistos.add(id);
            res.add({
              'id': id,
              'nombre': aTexto(cv['nombre']).isNotEmpty ? aTexto(cv['nombre']) : aTexto(cv['customer_name']),
              'empresa': aTexto(cv['empresa']),
              'rif': aTexto(cv['rif']).isNotEmpty ? aTexto(cv['rif']) : aTexto(cv['tax_number']),
              'telefono': aTexto(cv['telefono']).isNotEmpty ? aTexto(cv['telefono']) : aTexto(cv['mobile']),
              'deuda': aNum(cv['vencido_monto'] ?? cv['balance']),
              'en_revision': 0,
              'vendedor': '',
              'reciente': false,
            });
            if (res.length >= 40) break;
          }
        }
      } catch (_) {}
    }
    return res;
  }

  static ({List<Map<String, dynamic>> facturas, double descontado}) _descontarFacturasConCola(
    List<Map<String, dynamic>> crudas,
    Map<String, double> restantesPorFactura,
  ) {
    if (restantesPorFactura.isEmpty || crudas.isEmpty) {
      return (facturas: crudas, descontado: 0.0);
    }
    final salida = <Map<String, dynamic>>[];
    var descontadoTotal = 0.0;
    for (final f in crudas) {
      final numF = aTexto(f['numero']).trim();
      final enCola = numF.isEmpty ? 0.0 : (restantesPorFactura[numF] ?? 0.0);
      if (enCola <= 0.004) {
        salida.add(f);
        continue;
      }
      final dispOrig = aNum(f['disponible']);
      final aplicado = enCola > dispOrig ? dispOrig : enCola;
      final restante = enCola - aplicado;
      if (restante <= 0.004) {
        restantesPorFactura.remove(numF);
      } else {
        restantesPorFactura[numF] = restante;
      }
      descontadoTotal += aplicado;
      final nuevoDisp = ((dispOrig - aplicado) * 100).roundToDouble() / 100;
      if (nuevoDisp <= 0.009) {
        // Cubierta al 100 % por un cobro ya en cola en este teléfono: no se ofrece de nuevo para evitar doble cobro.
        continue;
      }
      final nuevoPagado = ((aNum(f['pagado']) + aplicado) * 100).roundToDouble() / 100;
      salida.add({
        ...f,
        'disponible': nuevoDisp,
        'pagado': nuevoPagado,
        'abono_cola_offline': (aplicado * 100).roundToDouble() / 100,
      });
    }
    return (facturas: salida, descontado: (descontadoTotal * 100).roundToDouble() / 100);
  }

  /// Construye localmente la respuesta equivalente a `GET /ajax/cobro?accion=cliente` para 1 o varios clientes.
  Future<Map<String, dynamic>?> armarClienteLocal(
    int uid,
    List<({int id, String nombre})> elegidos,
    String fecha,
  ) async {
    if (uid <= 0 || elegidos.isEmpty) return null;
    final p = await _leerPaquete(uid);
    if (p == null) return null;
    final mapaClientes = aMapa(p['clientes']);
    final ini = aMapa(p['inicio']);
    final tasas = await leerTasasDeFecha(uid, fecha) ?? aMapa(ini['tasas']);
    final abonosCola = await ColaCobrosOffline.instancia.abonosEnCola(uid);
    final restantesPorFac = Map<String, double>.from(abonosCola.porFactura);

    if (elegidos.length == 1) {
      final cid = elegidos.first.id;
      final guardado = aMapa(mapaClientes['$cid']);
      if (guardado.isEmpty) return null;
      final desc = _descontarFacturasConCola(aListaDeMapas(guardado['facturas']), restantesPorFac);
      final abonoCli = desc.descontado > 0 ? desc.descontado : (abonosCola.porCliente[cid] ?? 0.0);
      final deudaOrig = aNum(guardado['deuda']);
      final deudaNueva = abonoCli > 0 ? ((deudaOrig - abonoCli).clamp(0.0, double.infinity) * 100).roundToDouble() / 100 : deudaOrig;
      final enRevNueva = ((aNum(guardado['en_revision']) + abonoCli) * 100).roundToDouble() / 100;
      return {
        ...guardado,
        'facturas': desc.facturas,
        if (guardado.containsKey('deuda') || abonoCli > 0) 'deuda': deudaNueva,
        if (guardado.containsKey('en_revision') || abonoCli > 0) 'en_revision': enRevNueva,
        if (abonoCli > 0) 'en_cola_offline': (abonoCli * 100).roundToDouble() / 100,
        'ok': true,
        '_offline': true,
        if (tasas.isNotEmpty) 'tasas': tasas,
      };
    }

    // Varios clientes: combina facturas pendientes, marca números repetidos como `ambigua` y anula remanente.
    final combinadasCrudas = <Map<String, dynamic>>[];
    final conteoNum = <String, int>{};
    var enRevTotal = 0.0;
    String? tasaHabPrimero;
    var vendedorPrimero = '';
    var encontroAlguno = false;

    for (var idx = 0; idx < elegidos.length; idx++) {
      final cli = elegidos[idx];
      final guardado = aMapa(mapaClientes['${cli.id}']);
      if (guardado.isNotEmpty) encontroAlguno = true;
      if (idx == 0) {
        final th = aTexto(guardado['tasa_habitual']);
        tasaHabPrimero = th.isEmpty ? null : th;
        vendedorPrimero = aTexto(guardado['vendedor']);
      }
      enRevTotal += aNum(guardado['en_revision']);
      final nombreCli = cli.nombre.isNotEmpty ? cli.nombre : aTexto(guardado['nombre']);
      for (final f in aListaDeMapas(guardado['facturas'])) {
        combinadasCrudas.add({
          ...f,
          'contact_id': aInt(f['contact_id']) > 0 ? aInt(f['contact_id']) : cli.id,
          'cliente_nombre': aTexto(f['cliente_nombre']).isNotEmpty ? aTexto(f['cliente_nombre']) : nombreCli,
        });
      }
    }
    if (!encontroAlguno) return null;

    final descMulti = _descontarFacturasConCola(combinadasCrudas, restantesPorFac);
    final combinadas = descMulti.facturas;
    enRevTotal += descMulti.descontado;

    for (final f in combinadas) {
      final numF = aTexto(f['numero']);
      if (numF.isNotEmpty) conteoNum[numF] = (conteoNum[numF] ?? 0) + 1;
    }
    for (final f in combinadas) {
      final numF = aTexto(f['numero']);
      if ((conteoNum[numF] ?? 0) > 1) {
        f['ambigua'] = true;
      }
    }
    combinadas.sort((a, b) => aTexto(a['fecha']).compareTo(aTexto(b['fecha'])));

    return {
      'ok': true,
      '_offline': true,
      'facturas': combinadas,
      'saldo_a_favor': 0.0,
      'remanente': null,
      'mora': null,
      'clientes': [
        for (final c in elegidos) {'id': c.id, 'nombre': c.nombre},
      ],
      'tasa_habitual': tasaHabPrimero,
      if (tasas.isNotEmpty) 'tasas': tasas,
      'vendedor': vendedorPrimero,
      'en_revision': (enRevTotal * 100).roundToDouble() / 100,
      if (descMulti.descontado > 0) 'en_cola_offline': descMulti.descontado,
    };
  }

  Future<void> borrarTodo() async {
    _mem.clear();
    _escritosEnPrueba.clear();
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._mem.clear();
    instancia._escritosEnPrueba.clear();
    instancia._dirResuelto = null;
    carpetaDePrueba = null;
    ColaCobrosOffline.reiniciarParaPruebas();
  }
}

/// Cola persistente de cobros registrados sin señal (con copia local de fotos de comprobantes).
class ColaCobrosOffline {
  ColaCobrosOffline._();

  static final ColaCobrosOffline instancia = ColaCobrosOffline._();

  static String claveBandera(int uid) => 'u_${uid}_hay_cola_cobros';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  Directory? _dirResuelto;
  final Map<int, List<CobroPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  final Set<int> _sincronizando = {};
  bool puedeHaberPendientes = false;
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  void _notificar() => cambios.value++;

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/cobros_cola');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String uuid) {
    final limpia = uuid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'u_${uid}_$limpia.json';
  }

  Future<void> _escribirItem(Directory dir, CobroPendiente item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.claveUuid)}');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(item.toJson()), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _sincronizarBandera(int uid, AlmacenLocal? local) async {
    final hay = (_porUsuario[uid]?.isNotEmpty ?? false);
    puedeHaberPendientes = _porUsuario.values.any((l) => l.isNotEmpty);
    if (local != null && uid > 0) {
      await local.guardar(claveBandera(uid), hay ? '1' : '');
    }
  }

  List<CobroPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<CobroPendiente>.unmodifiable(l);
  }

  /// Devuelve los montos abonados en cobros pendientes en cola de [uid], indexados por número de factura y por `contact_id`.
  /// Si la cola aún no se cargó en RAM y hay bandera activa o carpeta de pruebas, la carga antes.
  Future<({Map<String, double> porFactura, Map<int, double> porCliente})> abonosEnCola(
    int uid, {
    AlmacenLocal? local,
  }) async {
    if (uid <= 0) return (porFactura: const <String, double>{}, porCliente: const <int, double>{});
    if (!_cargados.contains(uid) && (puedeHaberPendientes || carpetaDePrueba != null)) {
      await cargar(uid, local: local);
    }
    final lista = pendientesDe(uid);
    if (lista.isEmpty) return (porFactura: const <String, double>{}, porCliente: const <int, double>{});

    final porFactura = <String, double>{};
    final porCliente = <int, double>{};

    for (final cb in lista) {
      final cidPrincipal = aInt(cb.campos['contact_id']) > 0
          ? aInt(cb.campos['contact_id'])
          : (cb.clientes.isNotEmpty ? cb.clientes.first.id : 0);
      var asignadoFacturas = 0.0;
      final rawRep = cb.campos['reparto'] ?? '';
      if (rawRep.trim().isNotEmpty) {
        try {
          final dec = jsonDecode(rawRep);
          if (dec is List) {
            for (final item in dec) {
              final m = aMapa(item);
              final numF = aTexto(m['numero']).trim();
              final monto = aNum(m['monto']);
              if (numF.isNotEmpty && monto > 0) {
                porFactura[numF] = (porFactura[numF] ?? 0.0) + monto;
                asignadoFacturas += monto;
                final cidFac = aInt(m['contact_id']) > 0 ? aInt(m['contact_id']) : cidPrincipal;
                if (cidFac > 0) {
                  porCliente[cidFac] = (porCliente[cidFac] ?? 0.0) + monto;
                }
              }
            }
          }
        } catch (_) {}
      }
      if (asignadoFacturas <= 0.004 && cb.totalUsd > 0 && cidPrincipal > 0) {
        porCliente[cidPrincipal] = (porCliente[cidPrincipal] ?? 0.0) + cb.totalUsd;
      }
    }
    return (porFactura: porFactura, porCliente: porCliente);
  }

  Future<List<CobroPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
    if (uid <= 0) return const [];
    if (_cargados.contains(uid)) return pendientesDe(uid);
    if (local != null && !puedeHaberPendientes && carpetaDePrueba == null) {
      final flag = await local.leer(claveBandera(uid));
      if (flag != '1') {
        _cargados.add(uid);
        _porUsuario[uid] = [];
        return const [];
      }
      puedeHaberPendientes = true;
    }
    final lista = <CobroPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final c = CobroPendiente.fromJson(j);
            if (c.usuarioId == uid && c.claveUuid.isNotEmpty) lista.add(c);
          }
        } catch (_) {}
      }
    }
    lista.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _porUsuario[uid] = lista;
    _cargados.add(uid);
    await _sincronizarBandera(uid, local);
    return pendientesDe(uid);
  }

  /// Copia las fotos del comprobante a una carpeta persistente para que no desaparezcan antes de subir.
  Future<List<String>> copiarFotos(int uid, String uuid, List<File> originales) async {
    if (originales.isEmpty) return const [];
    final dir = await _baseDir();
    if (dir == null) return [for (final f in originales) f.path];
    final dirFotos = Directory('${dir.path}/fotos');
    if (!await dirFotos.exists()) await dirFotos.create(recursive: true);
    final limpia = uuid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final rutas = <String>[];
    for (var i = 0; i < originales.length; i++) {
      final orig = originales[i];
      final ext = orig.path.toLowerCase().endsWith('.pdf') ? 'pdf' : 'jpg';
      final destino = File('${dirFotos.path}/u_${uid}_${limpia}_$i.$ext');
      try {
        await copiarFotoOptimizada(orig, destino.path);
        rutas.add(destino.path);
      } catch (_) {
        rutas.add(orig.path);
      }
    }
    return rutas;
  }

  Future<CobroPendiente> encolar(CobroPendiente item, {AlmacenLocal? local}) async {
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    actual.removeWhere((x) => x.claveUuid == item.claveUuid);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(item.usuarioId);
    puedeHaberPendientes = true;
    final dir = await _baseDir();
    if (dir != null) await _escribirItem(dir, item);
    await _sincronizarBandera(item.usuarioId, local);
    _notificar();
    return item;
  }

  Future<void> eliminar(int uid, String uuid, {AlmacenLocal? local}) async {
    final lista = _porUsuario[uid];
    CobroPendiente? quitado;
    if (lista != null) {
      for (final x in lista) {
        if (x.claveUuid == uuid) {
          quitado = x;
          break;
        }
      }
      lista.removeWhere((x) => x.claveUuid == uuid);
    }
    final dir = await _baseDir();
    if (dir != null) {
      final f = File('${dir.path}/${_nombreArchivo(uid, uuid)}');
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
      if (quitado != null) {
        for (final rutaFoto in quitado.fotosLocales) {
          if (rutaFoto.contains('cobros_cola') || (carpetaDePrueba != null && rutaFoto.startsWith(carpetaDePrueba!.path))) {
            final ff = File(rutaFoto);
            if (await ff.exists()) {
              try {
                await ff.delete();
              } catch (_) {}
            }
          }
        }
      }
    }
    await _sincronizarBandera(uid, local);
    _notificar();
  }

  /// Sube los cobros pendientes del usuario en orden cronológico usando `cliente_uuid` idempotente.
  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0 || _sincronizando.contains(uid)) return 0;
    await cargar(uid, local: local);
    final cola = List<CobroPendiente>.from(_porUsuario[uid] ?? const []);
    if (cola.isEmpty) return 0;

    _sincronizando.add(uid);
    var enviados = 0;
    try {
      final dir = await _baseDir();
      for (final item in cola) {
        final archivos = <File>[
          for (final p in item.fotosLocales)
            if (File(p).existsSync()) File(p),
        ];
        final nombres = <String>[
          for (var i = 0; i < archivos.length; i++)
            'comprobante-${i + 1}.${archivos[i].path.toLowerCase().endsWith('.pdf') ? 'pdf' : 'jpg'}',
        ];
        try {
          final r = await api.enviarConFotos(
            '/ajax/cobro',
            campos: {
              'accion': 'guardar',
              'cliente_uuid': item.claveUuid,
              'conv': '${item.conv}',
              ...item.campos,
            },
            fotos: archivos,
            nombres: nombres,
          );
          if (aBool(r['ok'])) {
            await eliminar(uid, item.claveUuid, local: local);
            enviados++;
          } else {
            item.intentos++;
            final msg = aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : aTexto(r['error']);
            item.ultimoError = msg.isEmpty ? 'Revisa los datos del cobro.' : msg;
            if (dir != null) await _escribirItem(dir, item);
            _notificar();
          }
        } on ApiError catch (e) {
          if (e.sinRed) break;
          item.intentos++;
          item.ultimoError = e.mensaje;
          if (dir != null) await _escribirItem(dir, item);
          _notificar();
        } catch (_) {
          break;
        }
      }
    } finally {
      _sincronizando.remove(uid);
    }
    return enviados;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    _sincronizando.clear();
    puedeHaberPendientes = false;
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
    _notificar();
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._sincronizando.clear();
    instancia.puedeHaberPendientes = false;
    instancia._dirResuelto = null;
    carpetaDePrueba = null;
  }
}
