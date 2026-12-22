import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/cobros_offline.dart';
import '../modelos/montos.dart';
import '../modelos/util.dart';

export '../modelos/montos.dart';

// «Registrar un cobro» (fase 6, 22 oct 2026): el asistente de `public/chat-cobro.js` contra el MISMO endpoint
// (`ajax/cobro`), que valida y guarda con `CobroDelChat` y el `store` de CxC2. Las reglas que el servidor no repite
// (el reparto sugerido, la reserva del Desc.2) son las de la web, copiadas tal cual: `leerMonto` y `calcularReparto`.
//
// 27 oct 2026 (Marcos, `7a8bea52` en la web): primero las facturas y después cómo pagó, y el método lo manda la
// NEGOCIACIÓN de la venta (`moneda` de cada factura, la que guardó el POS): en divisa se cobra en divisa o en bolívares
// a la tasa USDT o más (`c235f73c`), a BCV en bolívares, y las dos no van en el mismo cobro. Los métodos de cada una
// los dice el servidor (`inicio.negociacion`), no la app. La regla es `App\Cxc2\MetodoPorNegociacion` y el servidor la
// vuelve a mirar al revisar y al guardar (`errores.monto` / `errores.tasa` / `errores.facturas`); aquí solo se enseña
// lo que deja. Con eso se fue `elegidasAlMarcar`: las facturas ya no se marcan contra un monto, que todavía no existe.
//
// 11 nov 2026 (Marcos, `f5204db8` en la web): al principio solo se elige el cliente; la foto y la referencia se piden
// DESPUÉS de la factura y el método (cliente → facturas → cómo pagó → foto → datos del pago → reparto → revisar). Y si
// el cliente tiene REMANENTE (su saldo a favor, `contacts.balance`: lo que sobró de otro cobro, un anticipo o una
// devolución; no el remanente de caja del POS), «Usar remanente» paga la factura sin foto ni referencia y dice de dónde
// viene. Es el «Anticipo» del formulario de CxC2 (`App\Cxc2\SaldoAFavor`); el servidor lo vuelve a mirar todo al guardar.

/// Las seis formas de pago del chat. `metodo` es lo que se manda; con divisa, además `tipo_divisa`.
const metodosCobro = <({String metodo, String? divisa, String texto})>[
  (metodo: 'transferencia', divisa: null, texto: 'Transferencia o pago móvil'),
  (metodo: 'efectivo_bs', divisa: null, texto: 'Efectivo en Bs'),
  (metodo: 'divisa', divisa: 'dolares', texto: 'Dólares en efectivo'),
  (metodo: 'divisa', divisa: 'binance', texto: 'Binance'),
  (metodo: 'divisa', divisa: 'zelle', texto: 'Zelle'),
  (metodo: 'divisa', divisa: 'banesco_panama', texto: 'Banesco Panamá'),
];

/// Pagar con el remanente del cliente (`SaldoAFavor::METODO`, el «Anticipo · Saldo a favor» de CxC2). No está entre
/// [metodosCobro] ni en `inicio.metodos`, que son los que traen dinero: solo se ofrece a quien tiene remanente.
const metodoRemanente = 'anticipo_cliente';

/// El título de cada paso (`PASOS` de la web). Desde el 11 nov 2026 primero el cliente (1) y la foto (4) después de las
/// facturas (2) y de cómo pagó (3); el reparto entre las facturas sigue siendo un paso aparte (6).
const titulosCobro = {
  1: '¿Quién te pagó?',
  2: '¿Qué factura paga?',
  3: '¿Cómo pagó?',
  4: 'Foto del comprobante',
  5: 'Datos del pago',
  6: 'Así se reparte',
  7: 'Revisa y envía',
};

/// En qué paso se corrige cada error del servidor (`PASO_DEL_ERROR`). Un método que la negociación no deja llega en
/// `monto` y una tasa menor que la USDT en una factura en divisa, en `tasa` (los dos a «Cómo pagó»); facturas de las
/// dos negociaciones, en `facturas` (al reparto, donde se quita una). Con remanente, «no tiene» o «ya va en otro cobro»
/// llegan en `monto` (a «Cómo pagó») y «cubre $X de la factura N», en `facturas` (al reparto, a bajar el monto).
const pasoDelError = {'foto': 4, 'cliente': 1, 'monto': 3, 'fecha': 3, 'tasa': 3, 'datos': 5, 'facturas': 6, 'revisar': 7, 'general': 7};

/// La tabla de la negociación de `inicio` (`MetodoPorNegociacion::METODOS`): `'divisa'` / `'bcv'` => los métodos con que
/// se cobra. Vacía si el servidor no la manda (uno de antes del 27 oct 2026): entonces no se restringe nada, como antes.
Map<String, List<String>> leerNegociacion(dynamic v) => {
      for (final e in aMapa(v).entries)
        if (e.value is List) e.key: (e.value as List).map(aTexto).where((m) => m.isNotEmpty).toList(),
    };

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

/// Lee la lista de clientes múltiples (`clientes`) enviada en un cobro o ficha.
List<({int id, String nombre})> leerClientesCobro(dynamic v) {
  final out = <({int id, String nombre})>[];
  final vistos = <int>{};
  for (final x in aListaDeMapas(v)) {
    final id = aInt(x['id']);
    final nombre = aTexto(x['nombre']).trim();
    if (id > 0 && vistos.add(id)) {
      out.add((id: id, nombre: nombre));
    }
  }
  return out;
}

/// Etiqueta corta de clientes para cabeceras y tarjetas (`Nombre (+N más)` si hay varios).
String etiquetaClientesCobro(List<({int id, String nombre})> lista, String principal) {
  if (lista.length > 1) {
    final primero = lista.first.nombre.isNotEmpty ? lista.first.nombre : principal;
    return '$primero (+${lista.length - 1} más)';
  }
  if (lista.length == 1 && lista.first.nombre.isNotEmpty) return lista.first.nombre;
  return principal;
}

/// Lista completa de nombres de clientes separada por ` · ` cuando hay varios.
String etiquetaClientesCobroCompleta(List<({int id, String nombre})> lista, String principal) {
  if (lista.length > 1) {
    final nombres = [for (final x in lista) if (x.nombre.isNotEmpty) x.nombre];
    if (nombres.isNotEmpty) return nombres.join(' · ');
  }
  return principal;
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
    this.moneda,
    this.cupoBcv,
    this.cupoDivisa,
    this.contactId,
    this.clienteNombre = '',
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
        moneda: _monedaDe(j['moneda']),
        cupoBcv: aNumONulo(j['cupo_bcv']),
        cupoDivisa: aNumONulo(j['cupo_divisa']),
        contactId: aInt(j['contact_id']) > 0 ? aInt(j['contact_id']) : null,
        clienteNombre: aTexto(j['cliente_nombre']).trim(),
      );

  static String? _monedaDe(dynamic v) {
    final m = aTexto(v).trim().toLowerCase();
    return m.isEmpty ? null : m;
  }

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

  /// La negociación del POS (27 oct 2026): `'divisa'`, `'bcv'`, `'mixta'` o null (las de antes y las migradas, o un
  /// servidor que no la manda). Decide con qué se cobra: ver [CobroEstado.metodosPermitidos].
  final String? moneda;
  final double? cupoBcv;
  final double? cupoDivisa;
  final int? contactId;
  final String clienteNombre;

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

/// Un movimiento que explica el remanente («De dónde viene», `SaldoAFavor::origen`): `tipo` es `devolucion`,
/// `sobrante`, `anticipo`, `caja` o `anterior` (este, sin fecha).
class OrigenRemanente {
  const OrigenRemanente({required this.tipo, required this.texto, required this.monto, required this.fecha});

  factory OrigenRemanente.fromJson(Map<String, dynamic> j) =>
      OrigenRemanente(tipo: aTexto(j['tipo']).trim(), texto: aTexto(j['texto']).trim(), monto: aNum(j['monto']), fecha: aTexto(j['fecha']).trim());

  final String tipo;
  final String texto;
  final double monto;

  /// `YYYY-MM-DD`, o vacía (el saldo «de antes» no la trae).
  final String fecha;
}

/// El remanente del cliente: su saldo a favor (`remanente` de la acción `cliente`, `SaldoAFavor::paraLaPantalla`).
class RemanenteCobro {
  const RemanenteCobro({required this.saldo, required this.pendiente, required this.disponible, required this.origen, required this.cubre});

  /// Null si el servidor no lo manda (el cliente no tiene saldo a favor, o un servidor de antes del 11 nov 2026).
  static RemanenteCobro? fromJson(dynamic v) {
    if (v is! Map<String, dynamic>) return null;
    return RemanenteCobro(
      saldo: aNum(v['saldo']),
      pendiente: aNum(v['pendiente']),
      disponible: aNum(v['disponible']),
      origen: aListaDeMapas(v['origen']).map(OrigenRemanente.fromJson).toList(),
      // Sin facturas que cubrir, el PHP lo manda como lista vacía (`[]`) y no como objeto: queda vacío.
      cubre: {for (final e in aMapa(v['cubre']).entries) e.key: aNum(e.value)},
    );
  }

  /// Todo lo que tiene a favor.
  final double saldo;

  /// Lo que ya va en cobros con remanente sin procesar: no se puede gastar dos veces.
  final double pendiente;

  /// [saldo] menos [pendiente]: lo que se puede usar ahora.
  final double disponible;
  final List<OrigenRemanente> origen;

  /// Número de factura => los dólares de ESA factura que cubre [disponible], cada una por separado (con una factura de
  /// la otra tasa, menos que el saldo). Las de número repetido no vienen.
  final Map<String, double> cubre;
}

/// El reparto del pago entre las facturas elegidas, en el orden en que se tocaron (`calcularReparto`).
///
/// Con remanente ([cubre], 11 nov 2026) no hay un total escrito: cada factura recibe hasta lo que el remanente le cubre
/// y lo que gasta una ya no está para la siguiente (`parte` es la fracción del remanente que queda, como la web). No
/// sobra nada: el total es la suma del reparto. Una factura que no viene en [cubre] no recibe nada.
({List<({String numero, double monto})> rep, double sobra}) calcularReparto(
  List<FacturaCobro> facturas,
  double total,
  List<String> elegidas,
  Map<String, double> manual, {
  Map<String, double>? cubre,
}) {
  final porNumero = {for (final f in facturas) f.numero: f};
  final conRemanente = cubre != null;
  var resto = total;
  var parte = 1.0;
  final rep = <({String numero, double monto})>[];
  for (final n in elegidas) {
    final f = porNumero[n];
    if (f == null || f.ambigua) continue;
    var tope = math.max(0.0, r2(f.disponible - (f.reservaDesc2 ? f.desc2 : 0)));
    final m = manual[n];
    if (m != null) tope = math.min(f.disponible, m);
    final cubreN = conRemanente ? (cubre[n] ?? 0.0) : 0.0;
    if (conRemanente) tope = math.min(tope, (cubreN * parte * 100 + 1e-6).floorToDouble() / 100);
    final aplica = r2(math.max(0.0, conRemanente ? tope : math.min(resto, tope)));
    if (aplica > 0.004) {
      rep.add((numero: n, monto: aplica));
      if (conRemanente) {
        parte = math.max(0.0, parte - aplica / cubreN);
      } else {
        resto = r2(resto - aplica);
      }
    }
  }
  return (rep: rep, sobra: conRemanente ? 0.0 : math.max(0.0, r2(resto)));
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

  /// `inicio.negociacion` (27 oct 2026): `'divisa'` / `'bcv'` => los métodos con que se cobra. Vacía = sin regla.
  Map<String, List<String>> negociacion = const {};

  // ── El cobro ──
  String uuid = nuevoUuid();
  final fotos = <File>[];
  ClienteCobro? cliente;
  bool multiCliente = false;
  List<ClienteCobro> clientes = [];
  List<FacturaCobro> facturas = const [];

  /// El remanente del cliente que manda `cliente` (11 nov 2026), o null si no tiene.
  RemanenteCobro? remanente;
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
  String ivaMoneda = 'usd';

  // ── Revisar y enviar ──
  int? editarId;
  int fotosExistentes = 0;
  Map<String, dynamic>? devolucionInfo;
  int? casheaCobroId;
  Map<String, dynamic>? casheaDetalle;
  bool revisando = false;
  Map<String, dynamic>? revision;
  Map<String, String> errores = const {};
  bool enviando = false;
  Map<String, dynamic>? enviado;
  bool modoOffline = false;

  // ── Buscar clientes ──
  List<ClienteCobro> resultados = const [];
  bool buscando = false;
  int _busqueda = 0;

  String get _claveBorrador => 'ghm_cobro_b_$miId';
  String get _claveMetodo => 'ghm_cobro_metodo_$miId';

  /// El último método usado, el que se guarda en [_claveMetodo]: con él empieza un cobro nuevo, como `ultimoMetodo()` de
  /// la web. El remanente nunca es «el último»: cada cliente tiene el suyo, o no lo tiene.
  ({String metodo, String? divisa})? _ultimoMetodo;

  String get hoy => aTexto(inicio['hoy']);
  String get minima => aTexto(inicio['minima']);
  bool get esCobranza => aBool(inicio['es_cobranza']);
  bool get puedeMultiCliente => aBool(inicio['puede_multi_cliente']) && editarId == null;
  bool get esMultiCliente => multiCliente && clientes.length > 1;
  String get etiquetaClientes =>
      etiquetaClientesCobro([for (final c in clientes) (id: c.id, nombre: c.nombre)], cliente?.nombre ?? '');
  String get etiquetaClientesCompleta =>
      etiquetaClientesCobroCompleta([for (final c in clientes) (id: c.id, nombre: c.nombre)], cliente?.nombre ?? '');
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

  /// Un pago por Binance: pide su referencia (30 oct 2026, Marcos: obligatoria, mínimo 6 dígitos; `esBinance` de la web).
  bool get esBinance => metodo == 'divisa' && divisa == 'binance';

  /// El paso 5 solo existe donde hay algo que poner: la cuenta y la referencia, la referencia de Binance o los billetes
  /// (`conDatos`).
  bool get conDatos => metodo == 'transferencia' || (metodo == 'divisa' && divisa == 'dolares') || esBinance;

  /// Pagar con el remanente del cliente (11 nov 2026): no entra dinero nuevo, así que no lleva foto ni referencia.
  bool get esRemanente => metodo == metodoRemanente;

  /// El remanente que se puede usar, o null: el botón «Usar remanente» solo sale con algo disponible (`remanenteCliente`
  /// de la web). Con todo su saldo ya en otro cobro sin procesar o con varios clientes, no sale.
  RemanenteCobro? get remanenteDisponible {
    if (esMultiCliente) return null;
    final r = remanente;
    return r != null && r.disponible > 0.004 ? r : null;
  }

  /// Los pasos de este cobro: con remanente, de «Cómo pagó» (3) al reparto (6), sin foto (4) ni datos del pago (5).
  List<int> get pasos => [1, 2, 3, if (!esRemanente) 4, if (conDatos) 5, 6, 7];

  double get montoNumero => leerMonto(monto);
  double get totalUsd => esBs ? (tasa > 0 ? r2(montoNumero / tasa) : 0) : montoNumero;

  /// Con remanente no hay IVA: no entra dinero. Soporta entrada en USD o en Bs cuando el método es en Bs.
  double get ivaUsd {
    if (!conIva || esRemanente) return 0;
    final v = leerMonto(iva);
    if (v <= 0) return 0;
    if (ivaMoneda == 'bs' && esBs) return tasa > 0 ? r2(v / tasa) : 0;
    return v;
  }

  /// Suma cubrible de las facturas elegidas (respetando desc. 2 y montos manuales).
  double get topeElegidas {
    final porNumero = {for (final f in facturas) f.numero: f};
    var total = 0.0;
    for (final n in elegidas) {
      final f = porNumero[n];
      if (f == null || f.ambigua) continue;
      var tope = math.max(0.0, r2(f.disponible - (f.reservaDesc2 ? f.desc2 : 0)));
      final m = manual[n];
      if (m != null) tope = math.min(f.disponible, m);
      total = r2(total + tope);
    }
    return total;
  }

  /// Lo que se reparte entre las facturas: el pago menos el IVA.
  double get paraFacturas => r2(totalUsd - math.min(ivaUsd, totalUsd));
  bool get ivaDemasiado => conIva && !esRemanente && ivaUsd >= totalUsd - 0.004 && ivaUsd > 0;

  /// Con remanente se reparte lo que cubre de cada factura (`rem.cubre`), sin un monto escrito; sin remanente que usar,
  /// no cubre nada.
  ({List<({String numero, double monto})> rep, double sobra}) get reparto => esRemanente
      ? calcularReparto(facturas, 0, elegidas, manual, cubre: remanenteDisponible?.cubre ?? const {})
      : calcularReparto(facturas, paraFacturas, elegidas, manual);

  /// Lo que se usa del remanente: la suma del reparto (no sobra nada).
  double get totalRemanente => r2(reparto.rep.fold<double>(0, (a, x) => a + x.monto));

  /// El total del cobro en dólares: lo que pagó o, con remanente, lo que se usa de él (`pagado` de la web).
  double get pagado => esRemanente ? totalRemanente : totalUsd;

  /// Lo que el remanente no alcanza a cubrir de las elegidas (sin el Desc.2 que se reserva): se registra después como
  /// otro cobro (`porCubrir - total` de `detalleRemanente`).
  double get faltaRemanente {
    var porCubrir = 0.0;
    for (final n in elegidas) {
      final f = facturas.where((x) => x.numero == n).firstOrNull;
      if (f != null) porCubrir += math.max(0.0, f.disponible - (f.reservaDesc2 ? f.desc2 : 0));
    }
    return r2(r2(porCubrir) - totalRemanente);
  }

  int get sumaBilletes => billetes.entries.fold(0, (a, e) => a + e.key * e.value);

  bool get refValida => RegExp(r'^\d{6,12}$').hasMatch(ref);

  /// La de Binance: mínimo 6 dígitos, solo números, sin tope (la regla de `CobroDelChat::validar` y de CxC2).
  bool get refBinanceValida => RegExp(r'^\d{6,}$').hasMatch(ref);

  // ── La negociación de la venta (27 oct 2026) ──

  /// La negociación de las facturas elegidas (`monedaElegida` de la web): la de la primera que trae una, o null si
  /// ninguna trae (las de antes) o el servidor no manda la tabla.
  String? get monedaElegida {
    for (final n in elegidas) {
      final f = facturas.where((x) => x.numero == n).firstOrNull;
      if (f != null && negociacion.containsKey(f.moneda)) return f.moneda;
    }
    return null;
  }

  /// Los métodos que deja la negociación de las elegidas; sin ella, los seis.
  List<({String metodo, String? divisa, String texto})> get metodosPermitidos {
    final vale = negociacion[monedaElegida];
    return vale == null ? metodosCobro : metodosCobro.where((x) => vale.contains(x.metodo)).toList();
  }

  bool get metodoPermitido => metodo != null && metodosPermitidos.any((x) => x.metodo == metodo && x.divisa == divisa);

  /// Una factura de la OTRA negociación que la ya elegida: se cobra aparte, no se puede marcar en este cobro. Una
  /// marcada no cuenta (si un borrador trae las dos, se puede desmarcar).
  bool seCobraAparte(FacturaCobro f) {
    final m = monedaElegida;
    if (elegidas.contains(f.numero)) return false;
    if (m == 'mixta') return true;
    if (f.moneda == 'mixta' && elegidas.isNotEmpty) return true;
    return m != null && negociacion.containsKey(f.moneda) && f.moneda != m;
  }

  /// Si tocarla la marca o la desmarca: una marcada siempre se puede quitar.
  bool sePuedeTocar(FacturaCobro f) => elegidas.contains(f.numero) || (f.elegible && !seCobraAparte(f));

  /// Lo vendido en divisa y pagado en bolívares va a la tasa USDT o más (27 oct 2026, `c235f73c` en la web): la BCV no
  /// sale y una escrita a mano no puede ser menor. Es la regla de la tasa, que la tabla `negociacion` no trae.
  bool get soloUsdt => monedaElegida == 'divisa' && esBs;

  /// La USDT del día del pago, para comparar (aunque ese día no valga, como la web); 0 si no se sabe.
  double get usdtDelDia => tasas['usdt']?.valor ?? 0.0;

  /// Una tasa menor que la USDT del día con una factura en divisa: no deja seguir. Sin la USDT no se compara (tampoco
  /// el servidor, `MetodoPorNegociacion::errorDeTasa`).
  bool get tasaBajoUsdt => soloUsdt && usdtDelDia > 0 && tasa > 0 && tasa + 0.0001 < usdtDelDia;

  /// Con [soloUsdt], la BCV (la habitual de muchos clientes) pasa a la USDT.
  void _tasaDeLaNegociacion() {
    if (soloUsdt && tasaTipo == 'bcv') {
      tasaTipo = 'usdt';
      ajustarTasa();
    }
  }

  /// Al llegar a «Cómo pagó» (como `pasoMonto` de la web): un método que la negociación no deja (el último que se usó,
  /// o uno de antes de volver atrás y cambiar las facturas) se quita, y hay que elegir; y en divisa pagado en
  /// bolívares, la tasa BCV pasa a la USDT. El remanente no mira la negociación (no trae dinero nuevo), pero se quita
  /// si el cliente ya no tiene nada disponible (un borrador, o el servidor que dijo que ya va en otro cobro).
  void ajustarALaNegociacion() {
    if (esRemanente ? remanenteDisponible == null : (metodo != null && !metodoPermitido)) {
      metodo = null;
      divisa = null;
    }
    if (!esBs && ivaMoneda == 'bs') ivaMoneda = 'usd';
    _tasaDeLaNegociacion();
    cambio();
  }

  // ── Abrir ──

  /// Pide `inicio` y dice si hay un borrador para seguir.
  Future<bool> iniciar() async {
    cargando = true;
    error = null;
    _avisar();
    unawaited(ColaCobrosOffline.instancia.cargar(miId, local: local));
    try {
      Map<String, dynamic>? r;
      try {
        r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'inicio'}));
      } on ApiError catch (e) {
        if (!e.sinRed) rethrow;
        r = await CobrosOffline.instancia.leerInicio(miId);
        if (r == null) rethrow;
      }
      inicio = r;
      modoOffline = esRespuestaOffline(r);
      if (!modoOffline) {
        unawaited(CobrosOffline.instancia.guardarInicioSuelto(miId, r));
      }
      negociacion = leerNegociacion(inicio['negociacion']);
      tasas = _leerTasas(inicio['tasas']);
      fecha = hoy;
      final m = await local.leer(_claveMetodo);
      if (m != null && m.contains('|')) {
        final p = m.split('|');
        if (metodosCobro.any((x) => x.metodo == p[0] && (x.divisa ?? '') == p[1])) {
          metodo = p[0];
          divisa = p[1].isEmpty ? null : p[1];
          _ultimoMetodo = (metodo: p[0], divisa: divisa);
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
      error = e.sinRed ? '${e.avisoCorto}. Conéctate a Wi-Fi para descargar tu cartera de cobros.' : e.mensaje;
    } on FormatException {
      await local.guardar(_claveBorrador, '');
    }
    cargando = false;
    _avisar();
    return false;
  }

  Map<String, TasaCobro> _leerTasas(dynamic v) => {for (final e in aMapa(v).entries) e.key: TasaCobro.fromJson(e.value)};

  /// Sigue el cobro a medias: todo lo guardado, también las fotos que sigan en el teléfono. Dice si quedó con su
  /// cliente y sus facturas cargadas: entonces se sigue en las facturas, como la web (`if (S.cliente && S.datosCliente)
  /// ir(2)`). Un borrador del orden de antes (la foto primero, hasta la 0.9.35) tiene las mismas claves y abre igual: no
  /// guardaba el paso, solo el cobro.
  Future<bool> seguirBorrador() async {
    final b = await local.leer(_claveBorrador);
    if (b == null || b.isEmpty) return false;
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
    ivaMoneda = aTexto(j['iva_moneda']) == 'bs' && esBs ? 'bs' : 'usd';
    fotos
      ..clear()
      ..addAll((j['fotos'] is List ? j['fotos'] as List : const []).map((p) => File(aTexto(p))).where((f) => f.existsSync()));
    // Con remanente la fecha es la de hoy (la pone el servidor): un borrador de anoche no la cambia.
    if (esRemanente) {
      fecha = hoy;
      otraFecha = false;
    }
    var listo = false;
    final multi = aBool(j['multi_cliente']);
    final listaMulti = [for (final x in aListaDeMapas(j['clientes'])) ClienteCobro.fromJson(x)];
    final c = j['cliente'];
    if (multi && listaMulti.length > 1) {
      multiCliente = true;
      clientes = listaMulti;
      cliente = ClienteCobro(
        id: listaMulti.first.id,
        nombre: listaMulti.first.nombre,
        empresa: listaMulti.first.empresa,
        rif: listaMulti.first.rif,
        telefono: listaMulti.first.telefono,
        deuda: r2(listaMulti.fold<double>(0, (a, x) => a + x.deuda)),
        enRevision: r2(listaMulti.fold<double>(0, (a, x) => a + x.enRevision)),
        vendedor: listaMulti.first.vendedor,
        reciente: false,
      );
      listo = await _cargarClientesMultiples(listaMulti, conservar: true) == null;
    } else if (c is Map<String, dynamic>) {
      multiCliente = false;
      clientes = [];
      cliente = ClienteCobro.fromJson(c);
      listo = await _cargarCliente(cliente!, conservar: true) == null;
    }
    _avisar();
    return listo;
  }

  /// Abre un cobro devuelto por CxC para corregirlo sobre el mismo `#id`.
  Future<bool> cargarParaEditar(int id) async {
    cargando = true;
    error = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/ajax/cobro', query: {'accion': 'para_editar', 'id': '$id'}));
      inicio = aMapa(r['inicio']);
      negociacion = leerNegociacion(inicio['negociacion']);
      final dc = aMapa(r['datos_cliente']);
      final cob = aMapa(r['cobro']);
      editarId = id;
      fotosExistentes = aInt(cob['fotos_existentes']);
      devolucionInfo = cob['devolucion'] is Map ? aMapa(cob['devolucion']) : null;
      casheaCobroId = aInt(cob['cashea_cobro_id']) > 0 ? aInt(cob['cashea_cobro_id']) : null;
      casheaDetalle = cob['cashea'] is Map ? aMapa(cob['cashea']) : null;
      fotos.clear();
      cliente = ClienteCobro.fromJson({
        ...aMapa(cob['cliente']),
        if (dc.containsKey('deuda')) 'deuda': dc['deuda'],
        if (dc.containsKey('en_revision')) 'en_revision': dc['en_revision'],
      });
      final clientesEdit = [for (final x in aListaDeMapas(cob['clientes'])) ClienteCobro.fromJson(x)];
      if (clientesEdit.length > 1) {
        multiCliente = true;
        clientes = clientesEdit;
      } else {
        multiCliente = false;
        clientes = [];
      }
      facturas = aListaDeMapas(dc['facturas']).map(FacturaCobro.fromJson).toList();
      remanente = RemanenteCobro.fromJson(dc['remanente']);
      tasaHabitual = aTexto(dc['tasa_habitual']).isEmpty ? null : aTexto(dc['tasa_habitual']);
      tasas = _leerTasas(dc['tasas'] ?? inicio['tasas']);
      metodo = aTexto(cob['metodo']).isEmpty ? null : aTexto(cob['metodo']);
      divisa = aTexto(cob['divisa']).isEmpty ? null : aTexto(cob['divisa']);
      final mVal = aNum(cob['monto']).toDouble();
      monto = mVal > 0 ? mVal.toStringAsFixed(2).replaceFirst('.', ',') : '';
      fecha = aTexto(cob['fecha']).isEmpty ? hoy : aTexto(cob['fecha']);
      otraFecha = fecha.isNotEmpty && fecha != hoy && fecha != ayer;
      tasaTipo = aTexto(cob['tasa_tipo']).isEmpty ? null : aTexto(cob['tasa_tipo']);
      tasa = aNum(cob['tasa']).toDouble();
      banco = aTexto(cob['banco']).isEmpty ? null : aTexto(cob['banco']);
      ref = aTexto(cob['ref']);
      billetes
        ..clear()
        ..addAll({for (final e in aMapa(cob['billetes']).entries) aInt(e.key): aInt(e.value)});
      final rep = aListaDeMapas(cob['reparto']);
      elegidas
        ..clear()
        ..addAll(rep.map((x) => aTexto(x['numero'])).where((n) => n.isNotEmpty));
      manual
        ..clear()
        ..addAll({
          for (final x in rep)
            if (aTexto(x['numero']).isNotEmpty && aNum(x['monto']) > 0) aTexto(x['numero']): aNum(x['monto']).toDouble(),
        });
      sobrante = aTexto(cob['sobrante']).isEmpty ? null : aTexto(cob['sobrante']);
      pagoConDescuento = aBool(cob['pago_con_descuento']);
      nota = aTexto(cob['nota']);
      final iVal = aNum(cob['iva']).toDouble();
      conIva = iVal > 0;
      iva = conIva ? iVal.toStringAsFixed(2).replaceFirst('.', ',') : '';
      ivaMoneda = 'usd';
      revision = null;
      errores = const {};
      enviado = null;
      cargando = false;
      _avisar();
      return true;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      cargando = false;
      _avisar();
      return false;
    }
  }

  Future<void> descartarBorrador() async {
    await local.guardar(_claveBorrador, '');
  }

  Future<void> _guardarBorrador() async {
    if (editarId != null || cliente == null || enviado != null) return;
    await local.guardar(
      _claveBorrador,
      jsonEncode({
        'uuid': uuid,
        'guardado': DateTime.now().toIso8601String(),
        'cliente': cliente!.toJson(),
        'multi_cliente': multiCliente,
        'clientes': [for (final c in clientes) c.toJson()],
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
        'iva_moneda': ivaMoneda,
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

  // ── Paso 4: las fotos ──
  // 11 nov 2026: después de la factura y el método, así que ya se sabe qué foto es (la del pago o la de los billetes).
  // El atajo «Efectivo en Bs» que tenía cuando era el primer paso se quitó: el método se elige en su paso.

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

  // ── Paso 1: el cliente ──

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
      if (esRespuestaOffline(r)) modoOffline = true;
      resultados = aListaDeMapas(r['clientes']).map(ClienteCobro.fromJson).toList();
    } on ApiError catch (e) {
      if (mia != _busqueda) return;
      if (e.sinRed) {
        modoOffline = true;
        final locales = await CobrosOffline.instancia.buscarClientesLocal(miId, t);
        if (mia != _busqueda) return;
        resultados = locales.map(ClienteCobro.fromJson).toList();
      } else {
        resultados = const [];
      }
    }
    buscando = false;
    _avisar();
  }

  /// Activa o desactiva la selección múltiple («Varios clientes»).
  void alternarModoMultiCliente(bool activo) {
    multiCliente = activo;
    if (activo) {
      if (clientes.isEmpty && cliente != null) {
        clientes = [cliente!];
      }
    } else {
      clientes = [];
    }
    _avisar();
  }

  /// Agrega o quita un cliente en la selección múltiple.
  void alternarClienteMulti(ClienteCobro c) {
    final i = clientes.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      clientes.removeAt(i);
    } else {
      clientes.add(c);
    }
    _avisar();
  }

  /// Quita un cliente de la selección múltiple por su id.
  void quitarClienteMulti(int id) {
    clientes.removeWhere((x) => x.id == id);
    _avisar();
  }

  /// Elige el cliente y trae sus facturas para la fecha del pago. Devuelve el error, o null.
  Future<String?> elegirCliente(ClienteCobro c) async {
    final otro = cliente?.id != c.id || esMultiCliente;
    if (otro) {
      elegidas.clear();
      manual.clear();
      sobrante = null;
    }
    final error = await _cargarCliente(c, conservar: !otro);
    if (error != null) return error;
    multiCliente = false;
    clientes = [];
    cliente = c;
    cambio();
    return null;
  }

  /// Carga facturas combinadas de varios clientes en un solo cobro.
  Future<String?> elegirClientesMultiples([List<ClienteCobro>? lista]) async {
    final elegidos = (lista ?? clientes).where((x) => x.id > 0).toList();
    if (elegidos.length < 2) return 'Elige al menos 2 clientes.';
    final nuevosIds = elegidos.map((x) => x.id).join(',');
    final antesIds = clientes.map((x) => x.id).join(',');
    final cambia = !esMultiCliente || antesIds != nuevosIds;
    if (cambia) {
      elegidas.clear();
      manual.clear();
      sobrante = null;
    }
    final error = await _cargarClientesMultiples(elegidos, conservar: !cambia);
    if (error != null) return error;
    multiCliente = true;
    clientes = List<ClienteCobro>.from(elegidos);
    cliente = ClienteCobro(
      id: elegidos.first.id,
      nombre: elegidos.first.nombre,
      empresa: elegidos.first.empresa,
      rif: elegidos.first.rif,
      telefono: elegidos.first.telefono,
      deuda: r2(elegidos.fold<double>(0, (a, x) => a + x.deuda)),
      enRevision: r2(elegidos.fold<double>(0, (a, x) => a + x.enRevision)),
      vendedor: elegidos.first.vendedor,
      reciente: false,
    );
    if (esRemanente) {
      metodo = null;
      divisa = null;
    }
    cambio();
    return null;
  }

  Future<String?> _cargarClientesMultiples(List<ClienteCobro> lista, {required bool conservar}) async {
    final ids = [for (final c in lista) if (c.id > 0) c.id];
    if (ids.length < 2) return 'Elige al menos 2 clientes.';
    final fechaRef = fecha.isEmpty ? hoy : fecha;
    try {
      Map<String, dynamic>? r;
      try {
        r = exigirExito(await api.get('/ajax/cobro', query: {
          'accion': 'cliente',
          'contact_id': '${ids.first}',
          'contacts_multiples': jsonEncode(ids),
          'fecha': fechaRef,
          if (editarId != null) 'editar_id': '$editarId',
        }));
      } on ApiError catch (e) {
        if (!e.sinRed || editarId != null) rethrow;
        r = await CobrosOffline.instancia.armarClienteLocal(
          miId,
          [for (final c in lista) if (c.id > 0) (id: c.id, nombre: c.nombre)],
          fechaRef,
        );
        if (r == null) rethrow;
      }
      if (esRespuestaOffline(r)) modoOffline = true;
      facturas = aListaDeMapas(r['facturas']).map(FacturaCobro.fromJson).toList();
      remanente = null;
      tasaHabitual = aTexto(r['tasa_habitual']).isEmpty ? null : aTexto(r['tasa_habitual']);
      if (r['tasas'] != null) tasas = _leerTasas(r['tasas']);
      if (tasaTipo == null || !conservar) {
        tasaTipo = tasaHabitual ?? 'bcv';
        ajustarTasa();
      }
      elegidas.removeWhere((n) => !facturas.any((f) => f.numero == n && f.elegible));
      return null;
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}: no hay facturas descargadas de esos clientes.' : e.mensaje;
    }
  }

  Future<String?> _cargarCliente(ClienteCobro c, {required bool conservar}) async {
    final fechaRef = fecha.isEmpty ? hoy : fecha;
    try {
      Map<String, dynamic>? r;
      try {
        r = exigirExito(await api.get('/ajax/cobro', query: {
          'accion': 'cliente',
          'contact_id': '${c.id}',
          'fecha': fechaRef,
          if (editarId != null) 'editar_id': '$editarId',
        }));
        if (!esRespuestaOffline(r) && editarId == null) {
          unawaited(CobrosOffline.instancia.guardarClienteSuelto(miId, c.id, r));
        }
      } on ApiError catch (e) {
        if (!e.sinRed || editarId != null) rethrow;
        r = await CobrosOffline.instancia.armarClienteLocal(miId, [(id: c.id, nombre: c.nombre)], fechaRef);
        if (r == null) rethrow;
      }
      if (esRespuestaOffline(r)) modoOffline = true;
      facturas = aListaDeMapas(r['facturas']).map(FacturaCobro.fromJson).toList();
      remanente = RemanenteCobro.fromJson(r['remanente']);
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
      return e.sinRed ? '${e.avisoCorto}: no hay facturas descargadas de este cliente.' : e.mensaje;
    }
  }

  /// Vuelve a pedir los datos del cliente (sus facturas y su remanente) sin cambiar nada de lo elegido: tras un error
  /// del remanente, para que «Cómo pagó» y el reparto enseñen lo que hay de verdad. Sin red se queda con lo que tenía.
  Future<void> refrescarCliente() async {
    if (esMultiCliente) {
      await _cargarClientesMultiples(clientes, conservar: true);
      _avisar();
      return;
    }
    final c = cliente;
    if (c == null) return;
    await _cargarCliente(c, conservar: true);
    _avisar();
  }

  // ── Paso 2: las facturas que paga ──

  /// Marca o desmarca una factura. Se eligen sin monto (27 oct 2026): el pago se reparte después (paso 6) en el orden
  /// en que se tocaron. Una que no se puede (repetida, ya cubierta o de la otra negociación) no se marca.
  void marcar(String numero) {
    if (elegidas.contains(numero)) {
      elegidas.remove(numero);
      manual.remove(numero);
    } else {
      final f = facturas.where((x) => x.numero == numero).firstOrNull;
      if (f == null || !sePuedeTocar(f)) return;
      elegidas.add(numero);
    }
    sobrante = null;
    cambio();
  }

  /// Lo que les queda por cubrir a las elegidas: el dato del botón «Siguiente».
  double get sumaElegidas => r2(facturas.where((f) => elegidas.contains(f.numero)).fold<double>(0, (a, f) => a + f.disponible));

  bool get puedeSeguirDeFacturas => elegidas.isNotEmpty;

  // ── Paso 3: método, monto, tasa y fecha ──

  /// Elige cómo pagó. Con [metodoRemanente] (el remanente del cliente) no hay dinero nuevo: ni IVA, ni sobrante, ni
  /// «pagó con descuento», ni otra fecha que hoy; y no se recuerda como «el último método», como la web. Termina cuando
  /// la fecha de hoy ya trajo sus tasas y las facturas (si hizo falta cambiarla); la pantalla no lo espera.
  Future<void> elegirMetodo(String m, String? d) async {
    metodo = m;
    divisa = d;
    if (m == metodoRemanente) {
      divisa = null;
      conIva = false;
      iva = '';
      ivaMoneda = 'usd';
      sobrante = null;
      pagoConDescuento = false;
      otraFecha = false;
      cambio();
      if (fecha != hoy) await ponerFecha(hoy);
      return;
    }
    if (!esBs && ivaMoneda == 'bs') ivaMoneda = 'usd';
    _ultimoMetodo = (metodo: m, divisa: d);
    local.guardar(_claveMetodo, '$m|${d ?? ''}');
    _tasaDeLaNegociacion();
    if (esEfectivo && !esCobranza && fecha != hoy) {
      await ponerFecha(hoy);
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
    if (tipo == 'bcv' && soloUsdt) return;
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
      final r = exigirExito(await api.get('/ajax/cobro', query: {
        'accion': 'tasas',
        'fecha': f,
        if (editarId != null) 'editar_id': '$editarId',
      }));
      tasas = _leerTasas(r['tasas']);
      ajustarTasa();
    } on ApiError catch (e) {
      if (e.sinRed) {
        modoOffline = true;
        final locales = await CobrosOffline.instancia.leerTasasDeFecha(miId, f);
        if (locales != null) {
          tasas = _leerTasas(locales);
          ajustarTasa();
        }
      }
    }
    if (esMultiCliente) {
      await _cargarClientesMultiples(clientes, conservar: true);
    } else {
      final c = cliente;
      if (c != null) await _cargarCliente(c, conservar: true);
    }
    cambio();
  }

  /// «Ayer» sale de la fecha de hoy del servidor, nunca del teléfono.
  String get ayer {
    final d = DateTime.tryParse(hoy);
    if (d == null) return hoy;
    final a = d.subtract(const Duration(days: 1));
    return '${a.year}-${'${a.month}'.padLeft(2, '0')}-${'${a.day}'.padLeft(2, '0')}';
  }

  /// Con un método que la negociación deja y, en divisa pagado en bolívares, la USDT o más: si no, el servidor lo
  /// rechaza igual (`errores.monto` / `errores.tasa`). Con remanente, que cubra algo de las facturas elegidas.
  bool get puedeSeguirDelMonto => esRemanente
      ? remanenteDisponible != null && totalRemanente > 0.004
      : metodoPermitido && montoNumero > 0 && (!esBs || tasa > 0) && !tasaBajoUsdt;

  // ── Paso 5: la cuenta y la referencia, o los billetes ──

  bool get puedeSeguirDeDatos {
    if (metodo == 'transferencia') return banco != null && refValida;
    if (esBinance) return refBinanceValida;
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

  // ── Paso 6: cómo se reparte entre las elegidas ──

  /// «Quitar»: la factura sale del cobro (y su monto escrito a mano).
  void quitar(String numero) {
    elegidas.remove(numero);
    manual.remove(numero);
    sobrante = null;
    cambio();
  }

  /// «Cambiar monto»: lo que se le abona a esa factura, hasta lo que le queda. 0 la quita.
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

  // ── Paso 7: revisar y enviar ──

  /// Los campos del cobro, como `campos()` de la web: números con punto, el reparto en JSON con números (así no pasan
  /// por la expresión del servidor, que salta en silencio un monto mal escrito). Con remanente el monto es lo que va a
  /// las facturas, y no hay tasa, cuenta, referencia, IVA, aviso de descuento ni fotos (la fecha la pone el servidor:
  /// hoy, que es la que lleva).
  Map<String, String> campos() {
    final r = reparto;
    final rem = esRemanente;
    return {
      'contact_id': '${cliente?.id ?? 0}',
      if (esMultiCliente) 'contacts_multiples': jsonEncode([for (final c in clientes) c.id]),
      'metodo': metodo ?? '',
      'tipo_divisa': metodo == 'divisa' ? (divisa ?? '') : '',
      'monto': numeroParaServidor(rem ? totalRemanente : montoNumero),
      'tasa': esBs ? numeroParaServidor(tasa, 4) : '',
      'tasa_tipo': esBs ? (tasaTipo ?? '') : '',
      'fecha': fecha,
      'banco': metodo == 'transferencia' ? (banco ?? '') : '',
      'ref': metodo == 'transferencia' || esBinance ? ref : '',
      'reparto': jsonEncode([for (final x in r.rep) {'numero': x.numero, 'monto': x.monto}]),
      'iva': numeroParaServidor(ivaUsd),
      'pago_con_descuento': pagoConDescuento && !rem ? '1' : '0',
      'nota': nota.trim(),
      'n_fotos': rem ? '0' : '${fotos.length}',
      if (r.sobra >= 0.005 && sobrante != null) 'anticipo_exceso': sobrante!,
      if (metodo == 'divisa' && divisa == 'dolares')
        for (final b in valoresBilletes) 'billetes_$b': '${billetes[b] ?? 0}',
      if (editarId != null) 'editar_id': '$editarId',
    };
  }

  /// Los errores por paso que trae una respuesta del servidor (`errores`), o, sin ellos, el `msg` como general.
  Map<String, String> _erroresDe(Map<String, dynamic>? r, String porDefecto) {
    final e = {for (final x in aMapa(r?['errores']).entries) x.key: aTexto(x.value)}..removeWhere((k, v) => v.trim().isEmpty);
    if (e.isNotEmpty) return e;
    final msg = aTexto(r?['msg']).isNotEmpty ? aTexto(r?['msg']) : aTexto(r?['error']);
    return {'general': msg.isEmpty ? porDefecto : msg};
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
        errores = _erroresDe(r, 'No se pudo revisar.');
      }
    } on ApiError catch (e) {
      if (e.sinRed && editarId == null) {
        modoOffline = true;
        errores = const {};
        revision = {
          'ok': true,
          'sin_red': true,
          'total_usd': pagado,
          'sobrante': reparto.sobra,
          'vendedor': cliente?.vendedor ?? '',
          'observacion': nota.trim(),
        };
      } else {
        errores = {'general': e.sinRed ? 'Sin conexión: editar un cobro devuelto requiere internet.' : e.mensaje};
      }
    }
    revisando = false;
    _avisar();
  }

  /// Último cobro guardado en cola sin conexión para permitir compartir su recibo PDF provisional al instante.
  CobroPendiente? ultimoCobroOffline;

  /// `guardar`: el cobro con sus fotos (con remanente, sin ninguna, aunque quedara alguna de antes de cambiar de
  /// método). Un reintento con la misma clave no lo duplica. Devuelve el error, o null. Lo que el servidor rechaza por
  /// paso (el 422 con `errores`, como la web) queda en [errores], cada uno con su «Corregir».
  Future<String?> enviar() async {
    if (enviando) return null;
    enviando = true;
    ultimoCobroOffline = null;
    _avisar();
    final conFotos = esRemanente ? const <File>[] : fotos;
    try {
      final r = await api.enviarConFotos(
        '/ajax/cobro',
        campos: {
          'accion': editarId != null ? 'editar' : 'guardar',
          if (editarId != null) 'editar_id': '$editarId' else 'cliente_uuid': uuid,
          if (editarId == null) 'conv': '$conv',
          ...campos(),
        },
        fotos: conFotos,
        // Cada uno con su extensión: un PDF que viaja como «.jpg» se guarda roto en CxC2.
        nombres: [
          for (var i = 0; i < conFotos.length; i++)
            'comprobante-${i + 1}.${conFotos[i].path.toLowerCase().endsWith('.pdf') ? 'pdf' : 'jpg'}',
        ],
      );
      if (!aBool(r['ok'])) {
        errores = _erroresDe(r, 'No se pudo enviar.');
        enviando = false;
        _avisar();
        return aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : (aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : errores.values.first);
      }
      enviado = r;
      if (editarId == null) await local.guardar(_claveBorrador, '');
      enviando = false;
      _avisar();
      return null;
    } on ApiError catch (e) {
      if (e.sinRed && editarId == null) {
        modoOffline = true;
        final rutasCopia = await ColaCobrosOffline.instancia.copiarFotos(miId, uuid, conFotos);
        final clientesLista = esMultiCliente
            ? [for (final c in clientes) (id: c.id, nombre: c.nombre)]
            : [if (cliente != null) (id: cliente!.id, nombre: cliente!.nombre)];
        final resumenFac = reparto.rep.map((x) => x.numero).join(', ');
        final item = CobroPendiente(
          usuarioId: miId,
          claveUuid: uuid,
          conv: conv,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          creadoEnIso: DateTime.now().toIso8601String(),
          clienteNombre: etiquetaClientes,
          clientes: clientesLista,
          totalUsd: pagado,
          metodo: metodo ?? '',
          divisa: divisa ?? '',
          fecha: fecha.isEmpty ? hoy : fecha,
          facturasResumen: resumenFac,
          campos: campos(),
          fotosLocales: rutasCopia,
        );
        await ColaCobrosOffline.instancia.encolar(item, local: local);
        ultimoCobroOffline = item;
        await local.guardar(_claveBorrador, '');
        enviado = {
          'ok': true,
          '_encolado_offline': true,
          'id': 0,
          'ficha': {
            'total_usd': pagado,
            'cliente': {'id': cliente?.id ?? 0, 'nombre': cliente?.nombre ?? ''},
            if (clientesLista.length > 1)
              'clientes': [
                for (final c in clientesLista) {'id': c.id, 'nombre': c.nombre},
              ],
          },
          'ficha_en': {'grupo': false, 'nombre': ''},
        };
        enviando = false;
        _avisar();
        return null;
      }
      if (e.cuerpo != null && aMapa(e.cuerpo!['errores']).isNotEmpty) errores = _erroresDe(e.cuerpo, e.mensaje);
      enviando = false;
      _avisar();
      if (e.status == 413) return 'Las fotos pesan demasiado: quita alguna.';
      if (e.sinRed) return 'Sin conexión: editar un cobro devuelto requiere internet.';
      return e.mensaje;
    }
  }

  /// «Nuevo cobro» u «Otro de este cliente»: todo de cero, con una clave nueva (la vieja daría el cobro anterior). Con el
  /// último método usado, como la web (`nuevo()`): el remanente no se arrastra al siguiente. Con el mismo cliente, sus
  /// facturas y su remanente se vuelven a pedir (`elegirCliente`): lo de antes ya no dice lo que queda.
  void nuevo({bool mismoCliente = false}) {
    final c = mismoCliente ? cliente : null;
    final esMultiMismo = mismoCliente && esMultiCliente;
    final listaMismo = esMultiMismo ? List<ClienteCobro>.from(clientes) : <ClienteCobro>[];
    final f = mismoCliente ? facturas : const <FacturaCobro>[];
    uuid = nuevoUuid();
    ultimoCobroOffline = null;
    fotos.clear();
    cliente = c;
    multiCliente = esMultiMismo;
    clientes = listaMismo;
    facturas = f;
    if (!mismoCliente) remanente = null;
    metodo = _ultimoMetodo?.metodo;
    divisa = _ultimoMetodo?.divisa;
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
    ivaMoneda = 'usd';
    revision = null;
    errores = const {};
    enviado = null;
    editarId = null;
    fotosExistentes = 0;
    devolucionInfo = null;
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
