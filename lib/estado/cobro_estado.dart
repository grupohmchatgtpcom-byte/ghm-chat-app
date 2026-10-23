import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/util.dart';

// «Registrar un cobro» (fase 6, 22 oct 2026): el asistente de `public/chat-cobro.js` contra el MISMO endpoint
// (`ajax/cobro`), que valida y guarda con `CobroDelChat` y el `store` de CxC2. Las reglas que el servidor no repite
// (el reparto sugerido, la reserva del Desc.2) son las de la web, copiadas tal cual: `leerMonto`, `calcularReparto` y
// `elegidasAlMarcar`.

/// Redondeo a céntimos como `r2` de la web (`Math.round((n + EPSILON) * 100) / 100`).
double r2(double n) => ((n + 2.220446049250313e-16) * 100).round() / 100;

/// Lo que se teclea o se pega: «117.512,23», «117512,23», «117,512.23» o «20.000» (miles, como se escribe aquí). El
/// último separador que aparece es el decimal; con solo comas, una es decimal y varias son miles; con solo puntos,
/// varios o tres cifras detrás son miles. Copia exacta de `leerMonto` de la web: si no, «1.500» serían 1,5 $.
double leerMonto(String? txt) {
  var s = (txt ?? '').replaceAll(RegExp(r'[^\d.,]'), '');
  if (s.isEmpty) return 0;
  final coma = s.lastIndexOf(',');
  final punto = s.lastIndexOf('.');
  if (coma >= 0 && punto >= 0) {
    final dec = coma > punto ? ',' : '.';
    s = s.split(dec == ',' ? '.' : ',').join().replaceFirst(dec, '.');
  } else if (coma >= 0) {
    final p = s.split(',');
    s = p.length > 2 ? p.join() : '${p[0]}.${p[1]}';
  } else if (punto >= 0) {
    final p = s.split('.');
    if (p.length > 2 || p[1].length == 3) s = p.join();
  }
  final n = double.tryParse(s);
  return n != null && n.isFinite && n > 0 ? r2(n) : 0;
}

/// Un número para el servidor: con punto, sin miles y a lo sumo 4 decimales (`CobroDelChat::numero`). El `toString`
/// de Dart puede dar `0.30000000000000004`, que el servidor no acepta.
String numeroParaServidor(double n, [int decimales = 2]) {
  final t = n.toStringAsFixed(decimales);
  return t.contains('.') ? t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : t;
}

/// Las seis formas de pago del chat. `metodo` es lo que se manda; con divisa, además `tipo_divisa`.
const metodosCobro = <({String metodo, String? divisa, String texto})>[
  (metodo: 'transferencia', divisa: null, texto: 'Transferencia o pago móvil'),
  (metodo: 'efectivo_bs', divisa: null, texto: 'Efectivo en Bs'),
  (metodo: 'divisa', divisa: 'dolares', texto: 'Dólares en efectivo'),
  (metodo: 'divisa', divisa: 'binance', texto: 'Binance'),
  (metodo: 'divisa', divisa: 'zelle', texto: 'Zelle'),
  (metodo: 'divisa', divisa: 'banesco_panama', texto: 'Banesco Panamá'),
];

/// El título de cada paso (`PASOS` de la web).
const titulosCobro = {
  1: 'Foto del comprobante',
  2: '¿Quién te pagó?',
  3: '¿Cuánto pagó?',
  4: 'Datos del pago',
  5: '¿Qué factura paga?',
  6: 'Revisa y envía',
};

/// En qué paso se corrige cada error del servidor (`PASO_DEL_ERROR`).
const pasoDelError = {'foto': 1, 'cliente': 2, 'monto': 3, 'fecha': 3, 'tasa': 3, 'datos': 4, 'facturas': 5, 'revisar': 6, 'general': 6};

/// Un cliente de la cartera (`ClienteCard`).
class ClienteCobro {
  ClienteCobro({
    required this.id,
    required this.nombre,
    required this.empresa,
    required this.rif,
    required this.telefono,
    required this.deuda,
    required this.enRevision,
    required this.vendedor,
    required this.reciente,
  });

  factory ClienteCobro.fromJson(Map<String, dynamic> j) => ClienteCobro(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']).trim(),
        empresa: aTexto(j['empresa']).trim(),
        rif: aTexto(j['rif']).trim(),
        telefono: aTexto(j['telefono']).trim(),
        deuda: aNum(j['deuda']),
        enRevision: aNum(j['en_revision']),
        vendedor: aTexto(j['vendedor']).trim(),
        reciente: aBool(j['reciente']),
      );

  final int id;
  final String nombre;
  final String empresa;
  final String rif;
  final String telefono;
  final double deuda;
  final double enRevision;
  final String vendedor;
  final bool reciente;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'empresa': empresa,
        'rif': rif,
        'telefono': telefono,
        'deuda': deuda,
        'en_revision': enRevision,
        'vendedor': vendedor,
        'reciente': reciente,
      };

  /// La línea de debajo del nombre: la empresa, o el RIF, o el teléfono.
  String get sub => empresa.isNotEmpty ? empresa : (rif.isNotEmpty ? rif : telefono);
}

/// Una factura pendiente del cliente para la fecha del pago (`cliente`).
class FacturaCobro {
  FacturaCobro({
    required this.numero,
    required this.fecha,
    required this.total,
    required this.saldo,
    required this.vence,
    required this.diasVencida,
    required this.yaReportado,
    required this.disponible,
    required this.desc2,
    required this.reservaDesc2,
    required this.ambigua,
  });

  factory FacturaCobro.fromJson(Map<String, dynamic> j) => FacturaCobro(
        numero: aTexto(j['numero']),
        fecha: aTexto(j['fecha']),
        total: aNum(j['total']),
        saldo: aNum(j['saldo']),
        vence: aTexto(j['vence']),
        diasVencida: aInt(j['dias_vencida']),
        yaReportado: aNum(j['ya_reportado']),
        disponible: aNum(j['disponible']),
        desc2: aNum(j['desc2']),
        reservaDesc2: aBool(j['reserva_desc2']),
        ambigua: aBool(j['ambigua']),
      );

  /// Tal cual lo manda el servidor (los ceros de delante cuentan).
  final String numero;

  /// `dd/mm/YYYY` (ya formateada); [vence] viene `YYYY-MM-DD`.
  final String fecha;
  final double total;
  final double saldo;
  final String vence;
  final int diasVencida;

  /// Lo que otros cobros sin procesar ya le asignan: no se puede volver a cobrar.
  final double yaReportado;
  final double disponible;

  /// El descuento por pronto pago que la factura aún tiene: se reserva si el cliente va al día en esa fecha.
  final double desc2;
  final bool reservaDesc2;

  /// El mismo número dos veces en este cliente: no se puede elegir.
  final bool ambigua;

  bool get elegible => !ambigua && disponible > 0.004;
}

/// Una tasa del día del pago: su valor y, si no vale, por qué.
class TasaCobro {
  const TasaCobro({required this.valor, required this.ok, required this.motivo});

  factory TasaCobro.fromJson(dynamic v) {
    final j = aMapa(v);
    return TasaCobro(valor: aNum(j['valor']), ok: aBool(j['ok']), motivo: aTexto(j['motivo']).trim());
  }

  final double valor;
  final bool ok;
  final String motivo;
}

/// El reparto del pago entre las facturas elegidas, en el orden en que se tocaron (`calcularReparto`).
({List<({String numero, double monto})> rep, double sobra}) calcularReparto(
  List<FacturaCobro> facturas,
  double total,
  List<String> elegidas,
  Map<String, double> manual,
) {
  final porNumero = {for (final f in facturas) f.numero: f};
  var resto = total;
  final rep = <({String numero, double monto})>[];
  for (final n in elegidas) {
    final f = porNumero[n];
    if (f == null || f.ambigua) continue;
    var tope = math.max(0.0, r2(f.disponible - (f.reservaDesc2 ? f.desc2 : 0)));
    final m = manual[n];
    if (m != null) tope = math.min(f.disponible, m);
    final aplica = r2(math.max(0.0, math.min(resto, tope)));
    if (aplica > 0.004) {
      rep.add((numero: n, monto: aplica));
      resto = r2(resto - aplica);
    }
  }
  return (rep: rep, sobra: math.max(0.0, r2(resto)));
}

/// Marcar una factura (`elegidasAlMarcar`): si queda pago por repartir, va detrás y recibe lo que queda; si ya está
/// repartido entero, se lo lleva ELLA (el cliente dijo que pagaba esa) y las que se quedan sin nada se desmarcan.
List<String> elegidasAlMarcar(List<FacturaCobro> facturas, double total, List<String> elegidas, Map<String, double> manual, String numero) {
  final sin = elegidas.where((n) => n != numero).toList();
  final antes = calcularReparto(facturas, total, sin, manual);
  if (antes.rep.isEmpty || antes.sobra >= 0.005) return [...sin, numero];
  final primero = [numero, ...sin];
  final reciben = calcularReparto(facturas, total, primero, manual).rep.map((x) => x.numero).toSet();
  return primero.where(reciben.contains).toList();
}

/// El cobro en curso (el `S` de la web) y lo que el servidor dijo al abrir (`inicio`). Se guarda como borrador en el
/// teléfono (12 horas, solo con cliente) con su clave de envío: un reintento tras cerrar la app no duplica el cobro.
class CobroEstado extends ChangeNotifier {
  CobroEstado({required this.api, required this.local, required this.miId, this.conv = 0});

  final Api api;
  final AlmacenLocal local;
  final int miId;

  /// El grupo desde el que se abrió la herramienta: la ficha queda ahí (0, en «Tú»).
  final int conv;

  Map<String, dynamic> inicio = const {};
  bool cargando = true;
  String? error;

  // ── El cobro ──
  String uuid = nuevoUuid();
  final fotos = <File>[];
  ClienteCobro? cliente;
  List<FacturaCobro> facturas = const [];
  String? tasaHabitual;
  String? metodo;
  String? divisa;
  String monto = '';
  String? tasaTipo;
  double tasa = 0;
  Map<String, TasaCobro> tasas = const {};
  String fecha = '';
  bool otraFecha = false;
  String? banco;
  String ref = '';
  final billetes = <int, int>{};
  final elegidas = <String>[];
  final manual = <String, double>{};

  /// La respuesta a «¿quedan a favor del cliente?»: `'1'`, `'0'` o null mientras no se contesta.
  String? sobrante;
  bool pagoConDescuento = false;
  String nota = '';
  bool conIva = false;
  String iva = '';

  // ── Revisar y enviar ──
  bool revisando = false;
  Map<String, dynamic>? revision;
  Map<String, String> errores = const {};
  bool enviando = false;
  Map<String, dynamic>? enviado;

  // ── Buscar clientes ──
  List<ClienteCobro> resultados = const [];
  bool buscando = false;
  int _busqueda = 0;

  String get _claveBorrador => 'ghm_cobro_b_$miId';
  String get _claveMetodo => 'ghm_cobro_metodo_$miId';

  String get hoy => aTexto(inicio['hoy']);
  String get minima => aTexto(inicio['minima']);
  bool get esCobranza => aBool(inicio['es_cobranza']);
  int get maxFotos => aInt(inicio['max_fotos']) > 0 ? aInt(inicio['max_fotos']) : 5;
  int get maxBytes => aInt(inicio['max_bytes']) > 0 ? aInt(inicio['max_bytes']) : 5242880;
  List<String> get bancos => (inicio['bancos'] is List ? inicio['bancos'] as List : const []).map(aTexto).where((b) => b.isNotEmpty).toList();
  List<int> get valoresBilletes {
    final l = (inicio['billetes'] is List ? inicio['billetes'] as List : const [1, 5, 10, 20, 50, 100]).map(aInt).where((b) => b > 0).toList()..sort();
    return l.reversed.toList();
  }

  List<ClienteCobro> get recientes => aListaDeMapas(inicio['recientes']).map(ClienteCobro.fromJson).toList();

  bool get esBs => metodo == 'transferencia' || metodo == 'efectivo_bs';

  /// El efectivo (Bs o dólares) va con la fecha de hoy, salvo para cobranza.
  bool get esEfectivo => metodo == 'efectivo_bs' || (metodo == 'divisa' && divisa == 'dolares');
  bool get tienePaso4 => metodo == 'transferencia' || (metodo == 'divisa' && divisa == 'dolares');
  List<int> get pasos => [1, 2, 3, if (tienePaso4) 4, 5, 6];

  double get montoNumero => leerMonto(monto);
  double get totalUsd => esBs ? (tasa > 0 ? r2(montoNumero / tasa) : 0) : montoNumero;
  double get ivaUsd => conIva ? leerMonto(iva) : 0;

  /// Lo que se reparte entre las facturas: el pago menos el IVA.
  double get paraFacturas => r2(totalUsd - math.min(ivaUsd, totalUsd));
  bool get ivaDemasiado => conIva && ivaUsd >= totalUsd - 0.004 && ivaUsd > 0;
  ({List<({String numero, double monto})> rep, double sobra}) get reparto => calcularReparto(facturas, paraFacturas, elegidas, manual);
  int get sumaBilletes => billetes.entries.fold(0, (a, e) => a + e.key * e.value);

  bool get refValida => RegExp(r'^\d{6,12}$').hasMatch(ref);

  // ── Abrir ──

  /// Pide `inicio` y dice si hay un borrador para seguir.
  Future<bool> iniciar() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      inicio = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'inicio'}));
      tasas = _leerTasas(inicio['tasas']);
      fecha = hoy;
      final m = await local.leer(_claveMetodo);
      if (m != null && m.contains('|')) {
        final p = m.split('|');
        if (metodosCobro.any((x) => x.metodo == p[0] && (x.divisa ?? '') == p[1])) {
          metodo = p[0];
          divisa = p[1].isEmpty ? null : p[1];
        }
      }
      cargando = false;
      _avisar();
      final b = await local.leer(_claveBorrador);
      if (b == null || b.isEmpty) return false;
      final j = jsonDecode(b);
      if (j is! Map<String, dynamic>) return false;
      final guardado = DateTime.tryParse(aTexto(j['guardado']));
      if (guardado == null || DateTime.now().difference(guardado) > const Duration(hours: 12) || j['cliente'] == null) {
        await local.guardar(_claveBorrador, '');
        return false;
      }
      return true;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
    } on FormatException {
      await local.guardar(_claveBorrador, '');
    }
    cargando = false;
    _avisar();
    return false;
  }

  Map<String, TasaCobro> _leerTasas(dynamic v) => {for (final e in aMapa(v).entries) e.key: TasaCobro.fromJson(e.value)};

  /// Sigue el cobro a medias: todo lo guardado, también las fotos que sigan en el teléfono.
  Future<void> seguirBorrador() async {
    final b = await local.leer(_claveBorrador);
    if (b == null || b.isEmpty) return;
    final j = aMapa(jsonDecode(b));
    uuid = aTexto(j['uuid']).isEmpty ? uuid : aTexto(j['uuid']);
    metodo = aTexto(j['metodo']).isEmpty ? null : aTexto(j['metodo']);
    divisa = aTexto(j['divisa']).isEmpty ? null : aTexto(j['divisa']);
    monto = aTexto(j['monto']);
    tasaTipo = aTexto(j['tasa_tipo']).isEmpty ? null : aTexto(j['tasa_tipo']);
    tasa = aNum(j['tasa']);
    fecha = aTexto(j['fecha']).isEmpty ? hoy : aTexto(j['fecha']);
    otraFecha = aBool(j['otra_fecha']);
    banco = aTexto(j['banco']).isEmpty ? null : aTexto(j['banco']);
    ref = aTexto(j['ref']);
    billetes
      ..clear()
      ..addAll({for (final e in aMapa(j['billetes']).entries) aInt(e.key): aInt(e.value)});
    elegidas
      ..clear()
      ..addAll((j['elegidas'] is List ? j['elegidas'] as List : const []).map(aTexto));
    manual
      ..clear()
      ..addAll({for (final e in aMapa(j['manual']).entries) e.key: aNum(e.value)});
    sobrante = aTexto(j['sobrante']).isEmpty ? null : aTexto(j['sobrante']);
    pagoConDescuento = aBool(j['pago_con_descuento']);
    nota = aTexto(j['nota']);
    conIva = aBool(j['con_iva']);
    iva = aTexto(j['iva']);
    fotos
      ..clear()
      ..addAll((j['fotos'] is List ? j['fotos'] as List : const []).map((p) => File(aTexto(p))).where((f) => f.existsSync()));
    final c = j['cliente'];
    if (c is Map<String, dynamic>) {
      cliente = ClienteCobro.fromJson(c);
      await _cargarCliente(cliente!, conservar: true);
    }
    _avisar();
  }

  Future<void> descartarBorrador() async {
    await local.guardar(_claveBorrador, '');
  }

  Future<void> _guardarBorrador() async {
    if (cliente == null || enviado != null) return;
    await local.guardar(
      _claveBorrador,
      jsonEncode({
        'uuid': uuid,
        'guardado': DateTime.now().toIso8601String(),
        'cliente': cliente!.toJson(),
        'metodo': metodo,
        'divisa': divisa,
        'monto': monto,
        'tasa_tipo': tasaTipo,
        'tasa': tasa,
        'fecha': fecha,
        'otra_fecha': otraFecha,
        'banco': banco,
        'ref': ref,
        'billetes': {for (final e in billetes.entries) '${e.key}': e.value},
        'elegidas': elegidas,
        'manual': manual,
        'sobrante': sobrante,
        'pago_con_descuento': pagoConDescuento,
        'nota': nota,
        'con_iva': conIva,
        'iva': iva,
        'fotos': fotos.map((f) => f.path).toList(),
      }),
    );
  }

  /// Algo cambió en el cobro: se repinta y se guarda el borrador.
  void cambio() {
    revision = null;
    errores = const {};
    _avisar();
    _guardarBorrador();
  }

  // ── Paso 1: las fotos ──

  /// Agrega fotos o PDF. Devuelve el aviso de lo que no entró, o null.
  String? agregarFotos(List<File> nuevas) {
    String? aviso;
    for (final f in nuevas) {
      if (fotos.length >= maxFotos) {
        aviso = 'Como máximo $maxFotos fotos.';
        break;
      }
      final nombre = f.path.toLowerCase();
      if (!RegExp(r'\.(jpe?g|png|webp|heic|heif|pdf)$').hasMatch(nombre)) {
        aviso = 'Solo fotos o PDF.';
        continue;
      }
      final pesa = f.existsSync() ? f.lengthSync() : 0;
      if (pesa > maxBytes) {
        aviso = 'Esa foto pesa más de ${(maxBytes / 1048576).round()} MB.';
        continue;
      }
      fotos.add(f);
    }
    cambio();
    return aviso;
  }

  void quitarFoto(int i) {
    if (i >= 0 && i < fotos.length) fotos.removeAt(i);
    cambio();
  }

  /// El atajo «Efectivo en Bs» del paso 1: el método y la fecha de hoy.
  Future<void> efectivoBs() async {
    metodo = 'efectivo_bs';
    divisa = null;
    await local.guardar(_claveMetodo, 'efectivo_bs|');
    await ponerFecha(hoy);
  }

  // ── Paso 2: el cliente ──

  Future<void> buscar(String q) async {
    final mia = ++_busqueda;
    final t = q.trim();
    if (t.length < 2) {
      resultados = const [];
      buscando = false;
      _avisar();
      return;
    }
    buscando = true;
    _avisar();
    try {
      final r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'clientes', 'q': t}));
      if (mia != _busqueda) return;
      resultados = aListaDeMapas(r['clientes']).map(ClienteCobro.fromJson).toList();
    } on ApiError {
      if (mia != _busqueda) return;
      resultados = const [];
    }
    buscando = false;
    _avisar();
  }

  /// Elige el cliente y trae sus facturas para la fecha del pago. Devuelve el error, o null.
  Future<String?> elegirCliente(ClienteCobro c) async {
    final otro = cliente?.id != c.id;
    if (otro) {
      elegidas.clear();
      manual.clear();
      sobrante = null;
    }
    final error = await _cargarCliente(c, conservar: !otro);
    if (error != null) return error;
    cliente = c;
    cambio();
    return null;
  }

  Future<String?> _cargarCliente(ClienteCobro c, {required bool conservar}) async {
    try {
      final r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'cliente', 'contact_id': '${c.id}', 'fecha': fecha.isEmpty ? hoy : fecha}));
      facturas = aListaDeMapas(r['facturas']).map(FacturaCobro.fromJson).toList();
      tasaHabitual = aTexto(r['tasa_habitual']).isEmpty ? null : aTexto(r['tasa_habitual']);
      if (r['tasas'] != null) tasas = _leerTasas(r['tasas']);
      if (tasaTipo == null || !conservar) {
        tasaTipo = tasaHabitual ?? 'bcv';
        ajustarTasa();
      }
      // Lo elegido que ya no está (o ya no se puede) se quita.
      elegidas.removeWhere((n) => !facturas.any((f) => f.numero == n && f.elegible));
      return null;
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}: no se pudo cargar el cliente.' : e.mensaje;
    }
  }

  // ── Paso 3: método, monto, tasa y fecha ──

  void elegirMetodo(String m, String? d) {
    metodo = m;
    divisa = d;
    local.guardar(_claveMetodo, '$m|${d ?? ''}');
    if (esEfectivo && !esCobranza && fecha != hoy) {
      ponerFecha(hoy);
      return;
    }
    cambio();
  }

  /// La tasa elegida, del día: la del servidor si vale; si no, 0 (hay que elegir otra).
  void ajustarTasa() {
    if (tasaTipo == 'otra') return;
    final t = tasas[tasaTipo ?? 'bcv'];
    tasa = t != null && t.ok ? t.valor : 0;
  }

  void elegirTasa(String tipo) {
    tasaTipo = tipo;
    if (tipo == 'otra') {
      tasa = 0;
    } else {
      ajustarTasa();
    }
    cambio();
  }

  void ponerOtraTasa(String txt) {
    tasa = leerMonto(txt);
    cambio();
  }

  /// Cambia la fecha del pago: las tasas de ese día y las facturas con ella (la reserva del Desc.2 depende del día).
  Future<void> ponerFecha(String f) async {
    fecha = f;
    try {
      final r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'tasas', 'fecha': f}));
      tasas = _leerTasas(r['tasas']);
      ajustarTasa();
    } on ApiError {
      // Se queda con las tasas que había; el servidor lo revisa al enviar.
    }
    final c = cliente;
    if (c != null) await _cargarCliente(c, conservar: true);
    cambio();
  }

  /// «Ayer» sale de la fecha de hoy del servidor, nunca del teléfono.
  String get ayer {
    final d = DateTime.tryParse(hoy);
    if (d == null) return hoy;
    final a = d.subtract(const Duration(days: 1));
    return '${a.year}-${'${a.month}'.padLeft(2, '0')}-${'${a.day}'.padLeft(2, '0')}';
  }

  bool get puedeSeguirDelPaso3 => metodo != null && montoNumero > 0 && (!esBs || tasa > 0);

  // ── Paso 4 ──

  bool get puedeSeguirDelPaso4 {
    if (metodo == 'transferencia') return banco != null && refValida;
    if (metodo == 'divisa' && divisa == 'dolares') return sumaBilletes > 0 && (sumaBilletes - montoNumero).abs() < 0.005;
    return true;
  }

  /// El banco que sale elegido: el único, o el último usado si está en la lista.
  void bancoPorDefecto() {
    if (banco != null && bancos.contains(banco)) return;
    final b = bancos;
    final ultimo = aTexto(inicio['ultimo_banco']);
    banco = b.length == 1 ? b.first : (b.contains(ultimo) ? ultimo : null);
  }

  // ── Paso 5: las facturas ──

  void marcar(String numero) {
    if (elegidas.contains(numero)) {
      elegidas.remove(numero);
      manual.remove(numero);
    } else {
      final nuevas = elegidasAlMarcar(facturas, paraFacturas, elegidas, manual, numero);
      elegidas
        ..clear()
        ..addAll(nuevas);
    }
    sobrante = null;
    cambio();
  }

  /// «Cambiar monto»: lo que se le abona a esa factura, hasta lo que le queda. 0 la desmarca.
  void ponerMonto(String numero, String txt) {
    final f = facturas.where((x) => x.numero == numero).firstOrNull;
    if (f == null) return;
    final v = math.min(f.disponible, leerMonto(txt));
    if (v <= 0) {
      elegidas.remove(numero);
      manual.remove(numero);
    } else {
      manual[numero] = v;
    }
    sobrante = null;
    cambio();
  }

  bool get preguntarSobrante => reparto.rep.isNotEmpty && reparto.sobra >= 0.005 && !ivaDemasiado && sobrante == null;

  // ── Paso 6: revisar y enviar ──

  /// Los campos del cobro, como `campos()` de la web: números con punto, el reparto en JSON con números (así no pasan
  /// por la expresión del servidor, que salta en silencio un monto mal escrito).
  Map<String, String> campos() {
    final r = reparto;
    return {
      'contact_id': '${cliente?.id ?? 0}',
      'metodo': metodo ?? '',
      'tipo_divisa': metodo == 'divisa' ? (divisa ?? '') : '',
      'monto': numeroParaServidor(montoNumero),
      'tasa': esBs ? numeroParaServidor(tasa, 4) : '',
      'tasa_tipo': esBs ? (tasaTipo ?? '') : '',
      'fecha': fecha,
      'banco': metodo == 'transferencia' ? (banco ?? '') : '',
      'ref': metodo == 'transferencia' ? ref : '',
      'reparto': jsonEncode([for (final x in r.rep) {'numero': x.numero, 'monto': x.monto}]),
      'iva': numeroParaServidor(ivaUsd),
      'pago_con_descuento': pagoConDescuento ? '1' : '0',
      'nota': nota.trim(),
      'n_fotos': '${fotos.length}',
      if (r.sobra >= 0.005 && sobrante != null) 'anticipo_exceso': sobrante!,
      if (metodo == 'divisa' && divisa == 'dolares')
        for (final b in valoresBilletes) 'billetes_$b': '${billetes[b] ?? 0}',
    };
  }

  /// `revisar`: el servidor valida todo (salvo los archivos, solo cuántos son) y dice los bloqueos y avisos.
  Future<void> revisar() async {
    revisando = true;
    revision = null;
    errores = const {};
    _avisar();
    try {
      final r = await api.get('/ajax/cobro', query: {'accion': 'revisar', ...campos()});
      if (aBool(r['ok'])) {
        revision = r;
      } else {
        errores = {for (final e in aMapa(r['errores']).entries) e.key: aTexto(e.value)};
        if (errores.isEmpty) errores = {'general': aTexto(r['msg']).isEmpty ? 'No se pudo revisar.' : aTexto(r['msg'])};
      }
    } on ApiError catch (e) {
      errores = {'general': e.sinRed ? 'Sin conexión: no se pudo revisar. Puedes enviarlo igual y el servidor lo revisa.' : e.mensaje};
      if (e.sinRed) revision = const {'ok': true, 'sin_red': true};
    }
    revisando = false;
    _avisar();
  }

  /// `guardar`: el cobro con sus fotos. Un reintento con la misma clave no lo duplica. Devuelve el error, o null.
  Future<String?> enviar() async {
    if (enviando) return null;
    enviando = true;
    _avisar();
    try {
      final r = await api.enviarConFotos(
        '/ajax/cobro',
        campos: {'accion': 'guardar', 'cliente_uuid': uuid, 'conv': '$conv', ...campos()},
        fotos: fotos,
        // Cada uno con su extensión: un PDF que viaja como «.jpg» se guarda roto en CxC2.
        nombres: [
          for (var i = 0; i < fotos.length; i++)
            'comprobante-${i + 1}.${fotos[i].path.toLowerCase().endsWith('.pdf') ? 'pdf' : 'jpg'}',
        ],
      );
      if (!aBool(r['ok'])) {
        enviando = false;
        _avisar();
        return aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : aTexto(r['error']);
      }
      enviado = r;
      await local.guardar(_claveBorrador, '');
      enviando = false;
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      if (e.status == 413) return 'Las fotos pesan demasiado: quita alguna.';
      if (e.sinRed) return 'Sin conexión: el cobro no salió. Sigue aquí; toca «Enviar» otra vez.';
      return e.mensaje;
    }
  }

  /// «Nuevo cobro» u «Otro de este cliente»: todo de cero, con una clave nueva (la vieja daría el cobro anterior).
  void nuevo({bool mismoCliente = false}) {
    final c = mismoCliente ? cliente : null;
    final f = mismoCliente ? facturas : const <FacturaCobro>[];
    uuid = nuevoUuid();
    fotos.clear();
    cliente = c;
    facturas = f;
    monto = '';
    tasaTipo = mismoCliente ? tasaTipo : null;
    banco = null;
    ref = '';
    billetes.clear();
    elegidas.clear();
    manual.clear();
    sobrante = null;
    pagoConDescuento = false;
    nota = '';
    conIva = false;
    iva = '';
    revision = null;
    errores = const {};
    enviado = null;
    fecha = hoy;
    otraFecha = false;
    ajustarTasa();
    _avisar();
  }

  // ── Mis cobros, el detalle y la factura ──

  Future<Map<String, dynamic>> misCobros() async => exigirExito(await api.get('/ajax/cobro', query: {'accion': 'mis_cobros'}));

  Future<Map<String, dynamic>> detalle(int id) async => aMapa(exigirExito(await api.get('/ajax/cobro', query: {'accion': 'detalle', 'id': '$id'}))['cobro']);

  Future<Map<String, dynamic>> factura(int contacto, String numero) async =>
      exigirExito(await api.get('/ajax/cobro', query: {'accion': 'factura', 'contact_id': '$contacto', 'numero': numero}));

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}
