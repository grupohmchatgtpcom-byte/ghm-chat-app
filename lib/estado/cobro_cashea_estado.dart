import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/montos.dart';
import '../modelos/tareas.dart' show sinAcentos;
import '../modelos/util.dart';

// «Cobro por Cashea» de facturas vencidas (app 0.9.40, 17 nov 2026), dentro de «Registrar un cobro». Pedido de Jesús: el
// cliente con facturas en bolívares vencidas hace más de 60 días paga el 40 % (la inicial) y Cashea financia el 60 %.
// El vendedor elige el cliente y las facturas, pago completo o abono, lo inicia (cobranza se entera por las Reglas), le
// enseña el QR de Cashea, marca si salió (con el N.º de orden) o no, y registra la inicial con su comprobante; el
// servidor guarda el cobro en CxC2 con su `store()` y deja la ficha en el chat.
//
// Habla con `api/chat/v1/cobro-cashea/…` (los mismos métodos de `CobroCasheaController` que usa la web,
// `public/chat-cobro-cashea.js`). Toda la regla vive en `App\Cxc2\CobroCashea`, que lo vuelve a mirar todo: aquí solo se
// repite lo que hace falta para enseñarlo en vivo (el 40/60 y el reparto del abono).

/// El N.º de orden de Cashea: el patrón de `App\Ventas\VentaCashea::ORDEN` (9 dígitos o más; varias, con «/»).
final ordenCasheaValida = RegExp(r'^\d{9,80}(/\d{9,80})*$');

/// Los motivos frecuentes de «No se pudo», los de la web.
const motivosCashea = ['Cashea no aprobó la compra', 'No le alcanzó el cupo', 'El cliente no tiene la app', 'El cliente decidió no hacerlo'];

/// Redondeo a 7 decimales como `r7` de `CobroCashea` / `chat-cobro-cashea.js`.
double r7(double n) => ((n + 2.220446049250313e-16) * 10000000).round() / 10000000;

/// Número con coma decimal y hasta [maxDec] decimales sin ceros sobrantes (`54,721345`, `60`).
String fmtPrecisoCashea(double n, [int maxDec = 7]) => numeroParaServidor(n, maxDec).replaceFirst('.', ',');

/// Porcentaje limpio para etiquetas (`60`, `54,7213`).
String fmtPctCashea(double n) => fmtPrecisoCashea(n, 4);

/// Lee un número con hasta 7 decimales (`pct` o `usd`) o 2 decimales (`bs`), distinguiendo miles de decimales según
/// [refMax] igual que `leerPreciso` de la web (`54,123` = 54.123 %, pero `510.039` en Bs = 510039).
double leerPrecisoCashea(String? txt, {String tipo = 'pct', double refMax = 100}) {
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
    if (p.length > 2) {
      s = p.join();
    } else if (p[1].length == 3 && tipo != 'pct') {
      final comoMiles = double.tryParse(p.join()) ?? 0;
      if (refMax <= 0 || comoMiles <= refMax * 1.05) s = p.join();
    }
  }
  final n = double.tryParse(s);
  if (n == null || !n.isFinite || n <= 0) return 0;
  return tipo == 'bs' ? r2(n) : r7(n);
}

/// Lo mismo que `CobroCashea::partes()`: Cashea el [financia] % redondeado a céntimos y el cliente el resto.
({double monto, double inicial, double financiado}) partesCashea(double monto, int financia) {
  final m = r2(monto < 0 ? 0 : monto);
  final financiado = r2(m * financia / 100);
  return (monto: m, inicial: r2(m - financiado), financiado: financiado);
}

/// Selección flexible de la inicial de Cashea (`40 % | 50 % | 60 % | Otro` con `%`, `$` o `Bs` de hasta 7 decimales).
class EstadoInicialCashea {
  EstadoInicialCashea({this.modo = '40', this.tipo = 'pct', this.valor = ''});

  /// `'40'`, `'50'`, `'60'`, `'70'` (en Cobranza) u `'otro'`.
  String modo;

  /// `'pct'`, `'usd'` o `'bs'` cuando [modo] es `'otro'`.
  String tipo;

  /// Valor libre escrito cuando [modo] es `'otro'`.
  String valor;

  EstadoInicialCashea copiar() => EstadoInicialCashea(modo: modo, tipo: tipo, valor: valor);
}

class CalculoInicialCashea {
  const CalculoInicialCashea({
    required this.monto,
    required this.inicial,
    required this.inicialExacto,
    required this.financiado,
    required this.bs,
    required this.pagaPct,
    required this.financiaPct,
    required this.valido,
    this.motivo = '',
  });

  final double monto;
  final double inicial;
  final double inicialExacto;
  final double financiado;
  final double bs;
  final double pagaPct;
  final double financiaPct;
  final bool valido;
  final String motivo;
}

/// Réplica exacta de `calcularInicial` (`public/chat-cobro-cashea.js`) y `CobroCashea::partesConInicial`.
CalculoInicialCashea calcularInicialCashea(
  double monto,
  EstadoInicialCashea ini, {
  double minPct = 40,
  double maxPct = 90,
  double tasa = 0,
}) {
  final m = r2(monto < 0 ? 0 : monto);
  if (m <= 0) {
    final pDef = ini.modo != 'otro' ? (double.tryParse(ini.modo) ?? minPct) : minPct;
    return CalculoInicialCashea(
      monto: 0,
      inicial: 0,
      inicialExacto: 0,
      financiado: 0,
      bs: 0,
      pagaPct: pDef,
      financiaPct: r7(100 - pDef),
      valido: true,
    );
  }
  if (ini.modo != 'otro') {
    final pctFijo = (double.tryParse(ini.modo) ?? minPct).clamp(minPct, maxPct);
    final finFijo = r2(m * (100 - pctFijo) / 100);
    final iniFijo = r2(m - finFijo);
    final iniExactoFijo = r7(m * pctFijo / 100);
    return CalculoInicialCashea(
      monto: m,
      inicial: iniFijo,
      inicialExacto: iniExactoFijo,
      financiado: finFijo,
      bs: tasa > 0 ? r2(iniFijo * tasa) : 0,
      pagaPct: pctFijo,
      financiaPct: r7(100 - pctFijo),
      valido: iniFijo > 0 && finFijo > 0,
      motivo: iniFijo <= 0 || finFijo <= 0 ? 'El monto es muy pequeño para Cashea.' : '',
    );
  }
  final txtLimpio = ini.valor.trim();
  if (txtLimpio.isEmpty) {
    final finBase = r2(m * (100 - minPct) / 100);
    final iniBase = r2(m - finBase);
    final que = ini.tipo == 'usd'
        ? 'el monto de inicial en dólares'
        : (ini.tipo == 'bs' ? 'el monto de inicial en bolívares' : 'el porcentaje de inicial');
    return CalculoInicialCashea(
      monto: m,
      inicial: iniBase,
      inicialExacto: iniBase,
      financiado: finBase,
      bs: tasa > 0 ? r2(iniBase * tasa) : 0,
      pagaPct: minPct,
      financiaPct: r7(100 - minPct),
      valido: false,
      motivo: 'Escribe $que (mínimo ${fmtPctCashea(minPct)} %).',
    );
  }
  if (ini.tipo == 'bs') {
    if (tasa <= 0) {
      return CalculoInicialCashea(
        monto: m,
        inicial: 0,
        inicialExacto: 0,
        financiado: m,
        bs: 0,
        pagaPct: 0,
        financiaPct: 100,
        valido: false,
        motivo: 'Falta la tasa BCV para calcular la inicial desde bolívares.',
      );
    }
    final minUsdBs = r2(m - r2(m * (100 - minPct) / 100));
    final maxUsdBs = r2(m - 0.01);
    final minBs = r2(minUsdBs * tasa);
    final maxBs = r2(maxUsdBs * tasa);
    final bsExacto = leerPrecisoCashea(txtLimpio, tipo: 'bs', refMax: m * tasa);
    final iniExactoBs = bsExacto > 0 ? r7(bsExacto / tasa) : 0.0;
    final iniRedBs = r2(iniExactoBs);
    final finRedBs = r2(m - iniRedBs);
    final pctRealBs = m > 0 ? r7((iniExactoBs / m) * 100) : 0.0;
    if (bsExacto <= 0) {
      return CalculoInicialCashea(
        monto: m,
        inicial: 0,
        inicialExacto: 0,
        financiado: m,
        bs: 0,
        pagaPct: 0,
        financiaPct: 100,
        valido: false,
        motivo: 'Escribe los bolívares exactos de inicial que pagó el cliente.',
      );
    }
    if (iniExactoBs + 0.000001 < minUsdBs && bsExacto + 0.05 < minBs) {
      return CalculoInicialCashea(
        monto: m,
        inicial: iniRedBs,
        inicialExacto: iniExactoBs,
        financiado: finRedBs,
        bs: bsExacto,
        pagaPct: pctRealBs,
        financiaPct: r7(100 - pctRealBs),
        valido: false,
        motivo: 'La inicial mínima es Bs ${formatoMonto(minBs)} (${_usd(minUsdBs)} · ${fmtPctCashea(minPct)} % del cobro).',
      );
    }
    if (iniRedBs >= m || finRedBs <= 0) {
      return CalculoInicialCashea(
        monto: m,
        inicial: iniRedBs,
        inicialExacto: iniExactoBs,
        financiado: finRedBs < 0 ? 0 : finRedBs,
        bs: bsExacto,
        pagaPct: pctRealBs,
        financiaPct: 0,
        valido: false,
        motivo: 'La inicial en Bs no puede cubrir todo el cobro (máximo Bs ${formatoMonto(maxBs)}).',
      );
    }
    return CalculoInicialCashea(
      monto: m,
      inicial: iniRedBs,
      inicialExacto: iniExactoBs,
      financiado: finRedBs,
      bs: bsExacto,
      pagaPct: pctRealBs,
      financiaPct: r7(100 - pctRealBs),
      valido: true,
    );
  }
  if (ini.tipo == 'usd') {
    final iniExactoUsd = leerPrecisoCashea(txtLimpio, tipo: 'usd', refMax: m);
    final iniRedUsd = r2(iniExactoUsd);
    final minUsd = r2(m - r2(m * (100 - minPct) / 100));
    final maxUsd = r2(m - 0.01);
    final finUsd = r2(m - iniRedUsd);
    final pctReal = m > 0 ? r7((iniExactoUsd / m) * 100) : 0.0;
    final bsUsd = tasa > 0 ? r2(iniExactoUsd * tasa) : 0.0;
    if (iniExactoUsd <= 0) {
      return CalculoInicialCashea(
        monto: m,
        inicial: 0,
        inicialExacto: 0,
        financiado: m,
        bs: 0,
        pagaPct: 0,
        financiaPct: 100,
        valido: false,
        motivo: 'Escribe el monto de inicial que pagó el cliente.',
      );
    }
    if (iniExactoUsd + 0.000001 < minUsd) {
      return CalculoInicialCashea(
        monto: m,
        inicial: iniRedUsd,
        inicialExacto: iniExactoUsd,
        financiado: finUsd,
        bs: bsUsd,
        pagaPct: pctReal,
        financiaPct: r7(100 - pctReal),
        valido: false,
        motivo: 'La inicial mínima es ${_usd(minUsd)} (${fmtPctCashea(minPct)} % del cobro).',
      );
    }
    if (iniRedUsd >= m || finUsd <= 0) {
      return CalculoInicialCashea(
        monto: m,
        inicial: iniRedUsd,
        inicialExacto: iniExactoUsd,
        financiado: finUsd < 0 ? 0 : finUsd,
        bs: bsUsd,
        pagaPct: pctReal,
        financiaPct: 0,
        valido: false,
        motivo: 'La inicial no puede cubrir todo el cobro (máximo ${_usd(maxUsd)}).',
      );
    }
    return CalculoInicialCashea(
      monto: m,
      inicial: iniRedUsd,
      inicialExacto: iniExactoUsd,
      financiado: finUsd,
      bs: bsUsd,
      pagaPct: pctReal,
      financiaPct: r7(100 - pctReal),
      valido: true,
    );
  }
  final pctVal = leerPrecisoCashea(txtLimpio, tipo: 'pct', refMax: 100);
  if (pctVal <= 0) {
    return CalculoInicialCashea(
      monto: m,
      inicial: 0,
      inicialExacto: 0,
      financiado: m,
      bs: 0,
      pagaPct: 0,
      financiaPct: 100,
      valido: false,
      motivo: 'Escribe un porcentaje entre ${fmtPctCashea(minPct)} % y ${fmtPctCashea(maxPct)} %.',
    );
  }
  if (pctVal + 0.0000001 < minPct) {
    final finBajo = r2(m * (100 - pctVal) / 100);
    final iniExactoBajo = r7(m * pctVal / 100);
    return CalculoInicialCashea(
      monto: m,
      inicial: r2(m - finBajo),
      inicialExacto: iniExactoBajo,
      financiado: finBajo,
      bs: tasa > 0 ? r2(iniExactoBajo * tasa) : 0,
      pagaPct: pctVal,
      financiaPct: r7(100 - pctVal),
      valido: false,
      motivo: 'La inicial en Cashea debe ser de al menos ${fmtPctCashea(minPct)} %.',
    );
  }
  if (pctVal - 0.0000001 > maxPct) {
    return CalculoInicialCashea(
      monto: m,
      inicial: m,
      inicialExacto: m,
      financiado: 0,
      bs: tasa > 0 ? r2(m * tasa) : 0,
      pagaPct: pctVal,
      financiaPct: 0,
      valido: false,
      motivo: 'El porcentaje de inicial no puede superar ${fmtPctCashea(maxPct)} %.',
    );
  }
  final finOk = r2(m * (100 - pctVal) / 100);
  final iniOk = r2(m - finOk);
  final iniExactoOk = r7(m * pctVal / 100);
  return CalculoInicialCashea(
    monto: m,
    inicial: iniOk,
    inicialExacto: iniExactoOk,
    financiado: finOk,
    bs: tasa > 0 ? r2(iniExactoOk * tasa) : 0,
    pagaPct: pctVal,
    financiaPct: r7(100 - pctVal),
    valido: iniOk > 0 && finOk > 0,
    motivo: iniOk <= 0 || finOk <= 0 ? 'El monto es muy pequeño para Cashea.' : '',
  );
}

/// Arma `inicial_pct`, `inicial_usd` o `inicial_bs` para el servidor (`CobroCashea::partesConInicial`).
Map<String, String> camposInicialParaServidor(
  EstadoInicialCashea ini, {
  double minPct = 40,
  double maxPct = 90,
  double montoRef = 1000000,
  double tasa = 0,
}) {
  if (ini.modo == 'otro') {
    if (ini.tipo == 'bs') {
      final bs = leerPrecisoCashea(ini.valor, tipo: 'bs', refMax: tasa > 0 ? montoRef * tasa : 1000000000);
      return bs > 0 ? {'inicial_bs': numeroParaServidor(bs, 2)} : const {};
    }
    if (ini.tipo == 'usd') {
      final usd = leerPrecisoCashea(ini.valor, tipo: 'usd', refMax: montoRef);
      return usd > 0 ? {'inicial_usd': numeroParaServidor(usd, 7)} : const {};
    }
    final p = leerPrecisoCashea(ini.valor, tipo: 'pct', refMax: 100);
    return p > 0 ? {'inicial_pct': numeroParaServidor(p, 7)} : const {};
  }
  final fijo = (double.tryParse(ini.modo) ?? minPct).clamp(minPct, maxPct);
  return {'inicial_pct': numeroParaServidor(fijo, 7)};
}

/// Reconstruye el selector desde un `CobroCashea` ya guardado en el servidor (`estadoInicialDeCobro` de la web).
EstadoInicialCashea estadoInicialDesdeCobro(CobroCashea k, {double minPct = 40, List<int> fijos = const [40, 50, 60]}) {
  final modoSrv = k.inicialModo;
  final pct = k.inicialPct > 0 ? k.inicialPct : (k.monto > 0 ? r7((k.inicial / k.monto) * 100) : minPct);
  final iniEx = k.inicialExacto > 0 ? k.inicialExacto : k.inicial;
  if (modoSrv == 'bs') {
    final bsG = k.pago != null && k.pago!.bs > 0 ? k.pago!.bs : (k.inicialBs ?? 0);
    return EstadoInicialCashea(modo: 'otro', tipo: 'bs', valor: bsG > 0 ? fmtPrecisoCashea(bsG, 2) : fmtPrecisoCashea(iniEx, 7));
  }
  if (modoSrv == 'usd') {
    return EstadoInicialCashea(modo: 'otro', tipo: 'usd', valor: fmtPrecisoCashea(iniEx, 7));
  }
  for (final f in fijos) {
    if ((pct - f).abs() < 0.0001 && modoSrv != 'usd' && modoSrv != 'bs') {
      return EstadoInicialCashea(modo: '$f', tipo: 'pct', valor: '');
    }
  }
  return EstadoInicialCashea(modo: 'otro', tipo: 'pct', valor: fmtPrecisoCashea(pct, 7));
}

/// `datos?accion=inicio`: las reglas, la tasa BCV de hoy, las cuentas y los procesos abiertos de quien mira.
class InicioCashea {
  InicioCashea({
    required this.dias,
    required this.financia,
    this.inicialMinPct = 40,
    this.inicialMaxPct = 90,
    required this.qr,
    required this.tasaOk,
    required this.tasa,
    required this.tasaMotivo,
    required this.bancos,
    required this.ultimoBanco,
    required this.esCobranza,
    required this.maxFotos,
    required this.abiertos,
  });

  /// La respuesta de un servidor que sabe del cobro por Cashea, o null. Un 200 sin `financia` no es de esta ruta (una
  /// app de prueba o un servidor que contesta otra cosa): no se ofrece el botón.
  static InicioCashea? deServidor(Map<String, dynamic> r) {
    final ok = r['ok'] == true || r['ok'] == 1;
    if (!ok || !r.containsKey('financia')) return null;
    final t = aMapa(r['tasa']);
    return InicioCashea(
      dias: aInt(r['dias']) > 0 ? aInt(r['dias']) : 60,
      financia: aInt(r['financia']) > 0 && aInt(r['financia']) < 100 ? aInt(r['financia']) : 60,
      inicialMinPct: aNum(r['inicial_min_pct']) > 0 ? aNum(r['inicial_min_pct']).toDouble() : 40,
      inicialMaxPct: aNum(r['inicial_max_pct']) > 0 ? aNum(r['inicial_max_pct']).toDouble() : 90,
      qr: aTexto(r['qr']),
      tasaOk: (t['ok'] == true || t['ok'] == 1) && aNum(t['valor']) > 0,
      tasa: aNum(t['valor']).toDouble(),
      tasaMotivo: aTexto(t['motivo']),
      bancos: [
        for (final b in (r['bancos'] is List ? r['bancos'] as List : const []))
          if (aTexto(b).isNotEmpty) aTexto(b)
      ],
      ultimoBanco: aTexto(r['ultimo_banco']),
      esCobranza: aBool(r['es_cobranza']),
      maxFotos: aInt(r['max_fotos']) > 0 ? aInt(r['max_fotos']) : 5,
      abiertos: [for (final a in aListaDeMapas(r['abiertos'])) ResumenCobroCashea.deServidor(a)],
    );
  }

  final int dias;
  final int financia;
  final double inicialMinPct;
  final double inicialMaxPct;

  /// La imagen del QR de Cashea (una URL entera).
  final String qr;
  final bool tasaOk;
  final double tasa;

  /// Por qué no hay tasa BCV de hoy («Sin tasa BCV de hoy…»).
  final String tasaMotivo;
  final List<String> bancos;
  final String ultimoBanco;
  final bool esCobranza;
  final int maxFotos;

  /// Los procesos abiertos sin registrar, para retomarlos.
  final List<ResumenCobroCashea> abiertos;

  int get paga => 100 - financia;

  String get sinTasa => tasaMotivo.isNotEmpty ? tasaMotivo : 'No hay tasa BCV de hoy: avísale a cobranza.';
}

/// Una fila de `abiertos` (y de `lista`).
class ResumenCobroCashea {
  ResumenCobroCashea({required this.id, required this.estado, required this.cliente, required this.vendedor, required this.monto});

  factory ResumenCobroCashea.deServidor(Map<String, dynamic> m) => ResumenCobroCashea(
        id: aInt(m['id']),
        estado: aTexto(m['estado']),
        cliente: aTexto(m['cliente']),
        vendedor: aTexto(m['vendedor']),
        monto: aNum(m['monto']).toDouble(),
      );

  final int id;
  final String estado;
  final String cliente;
  final String vendedor;
  final double monto;
}

/// Un cliente de `datos?accion=clientes`: lo que puede cobrar con Cashea.
class ClienteCashea {
  ClienteCashea({
    required this.id,
    required this.nombre,
    this.empresa = '',
    this.rif = '',
    this.telefono = '',
    this.vendedor = '',
    required this.deuda,
    required this.facturas,
    required this.dias,
    this.abierto,
  });

  factory ClienteCashea.deServidor(Map<String, dynamic> m) => ClienteCashea(
        id: aInt(m['id']),
        nombre: aTexto(m['nombre']),
        empresa: aTexto(m['empresa']),
        rif: aTexto(m['rif']),
        telefono: aTexto(m['telefono']),
        vendedor: aTexto(m['vendedor']),
        deuda: aNum(m['deuda']).toDouble(),
        facturas: aInt(m['facturas']),
        dias: aInt(m['dias']),
        abierto: m['abierto'] is Map ? aInt(aMapa(m['abierto'])['id']) : null,
      );

  final int id;
  final String nombre;
  final String empresa;
  final String rif;
  final String telefono;
  final String vendedor;
  final double deuda;

  /// Cuántas facturas entran.
  final int facturas;

  /// Los días de la más vencida.
  final int dias;

  /// El proceso abierto que ya tiene, si lo hay.
  final int? abierto;
}

/// Una factura de `datos?accion=cliente`.
class FacturaCashea {
  FacturaCashea(
      {required this.numero, this.fecha = '', this.vence = '', required this.dias, required this.saldo, required this.disponible, this.reportado = 0});

  factory FacturaCashea.deServidor(Map<String, dynamic> m) => FacturaCashea(
        numero: aTexto(m['numero']),
        fecha: aTexto(m['fecha']),
        vence: aTexto(m['vence']),
        dias: aInt(m['dias']),
        saldo: aNum(m['saldo']).toDouble(),
        disponible: aNum(m['disponible']).toDouble(),
        reportado: aNum(m['reportado']).toDouble(),
      );

  final String numero;
  final String fecha;
  final String vence;

  /// Días vencida.
  final int dias;
  final double saldo;

  /// Lo que se puede cobrar (el saldo sin lo ya reportado por otros cobros).
  final double disponible;

  /// Lo que otros cobros ya reportaron y está en revisión.
  final double reportado;
}

/// `datos?accion=cliente`: el cliente con sus facturas, de la más vieja a la más nueva.
class DetalleClienteCashea {
  DetalleClienteCashea(
      {required this.id,
      required this.nombre,
      this.empresa = '',
      this.rif = '',
      this.telefono = '',
      required this.deuda,
      this.abierto,
      required this.facturas});

  factory DetalleClienteCashea.deServidor(Map<String, dynamic> m) => DetalleClienteCashea(
        id: aInt(m['id']),
        nombre: aTexto(m['nombre']),
        empresa: aTexto(m['empresa']),
        rif: aTexto(m['rif']),
        telefono: aTexto(m['telefono']),
        deuda: aNum(m['deuda']).toDouble(),
        abierto: aInt(m['abierto']) > 0 ? aInt(m['abierto']) : null,
        facturas: [for (final f in aListaDeMapas(m['facturas'])) FacturaCashea.deServidor(f)],
      );

  final int id;
  final String nombre;
  final String empresa;
  final String rif;
  final String telefono;
  final double deuda;
  final int? abierto;
  final List<FacturaCashea> facturas;
}

/// Cómo se pagó la inicial, ya guardada en CxC2 (`cobro.pago`).
class PagoCobroCashea {
  PagoCobroCashea({required this.metodo, required this.metodoNombre, this.banco = '', this.ref = '', this.bs = 0, this.tasa = 0, this.fecha = ''});

  factory PagoCobroCashea.deServidor(Map<String, dynamic> m) => PagoCobroCashea(
        metodo: aTexto(m['metodo']),
        metodoNombre: aTexto(m['metodo_nombre']),
        banco: aTexto(m['banco']),
        ref: aTexto(m['ref']),
        bs: aNum(m['bs']).toDouble(),
        tasa: aNum(m['tasa']).toDouble(),
        fecha: aTexto(m['fecha']),
      );

  final String metodo;
  final String metodoNombre;
  final String banco;
  final String ref;
  final double bs;
  final double tasa;
  final String fecha;

  bool get esEfectivo => metodo == 'efectivo_bs';
}

/// Devolución de Cobranza al vendedor en un cobro Cashea (`cobro.devolucion`).
class DevolucionCashea {
  const DevolucionCashea({
    required this.activa,
    this.obs = '',
    this.por = '',
    this.fecha = '',
    this.puedeDevolver = false,
    this.puedeEditar = false,
  });

  factory DevolucionCashea.deServidor(Map<String, dynamic> m) => DevolucionCashea(
        activa: aBool(m['activa']),
        obs: aTexto(m['obs']),
        por: aTexto(m['por']),
        fecha: aTexto(m['fecha']),
        puedeDevolver: aBool(m['puede_devolver']),
        puedeEditar: aBool(m['puede_editar']),
      );

  final bool activa;
  final String obs;
  final String por;
  final String fecha;
  final bool puedeDevolver;
  final bool puedeEditar;
}

/// Un movimiento de `historial` / `historial_cambios` de un cobro Cashea.
class CambioHistorialCashea {
  const CambioHistorialCashea({
    required this.id,
    this.accion = '',
    required this.titulo,
    this.resumen = '',
    this.motivo = '',
    this.quien = '',
    this.fechaFmt = '',
    this.tono = 'gris',
  });

  factory CambioHistorialCashea.deServidor(Map<String, dynamic> m) => CambioHistorialCashea(
        id: aInt(m['id']),
        accion: aTexto(m['accion']),
        titulo: aTexto(m['titulo']),
        resumen: aTexto(m['resumen']),
        motivo: aTexto(m['motivo']),
        quien: aTexto(m['quien']),
        fechaFmt: aTexto(m['fecha_fmt']).isNotEmpty ? aTexto(m['fecha_fmt']) : aTexto(m['fecha']),
        tono: aTexto(m['tono']).isNotEmpty ? aTexto(m['tono']) : 'gris',
      );

  final int id;
  final String accion;
  final String titulo;
  final String resumen;
  final String motivo;
  final String quien;
  final String fechaFmt;
  final String tono;
}

/// Un proceso de cobro por Cashea (`cobro` de cada respuesta). Qué pantalla toca lo dice [estado]: `iniciado` → el QR y
/// luego la orden o «no se pudo»; `exitoso` → registrar; `registrado` → el resumen (o corregir si fue devuelto);
/// `no_exitoso` o `anulado` → cerrado.
class CobroCashea {
  CobroCashea({
    required this.id,
    required this.estado,
    this.estadoNombre = '',
    required this.clienteId,
    required this.clienteNombre,
    this.clienteRif = '',
    this.clienteTelefono = '',
    this.vendedor = '',
    this.esMio = true,
    this.modalidad = 'completo',
    this.deuda = 0,
    required this.monto,
    required this.inicial,
    this.inicialExacto = 0,
    this.inicialModo = 'pct',
    this.inicialPct = 0,
    required this.financiado,
    this.financiadoPct = 0,
    this.facturas = const [],
    this.orden = '',
    this.motivo = '',
    this.nota = '',
    this.creado = '',
    this.registro,
    this.registroEstado = '',
    this.pago,
    this.tasaBcv,
    this.inicialBs,
    this.puedeAnular = false,
    this.fotosExistentes = 0,
    this.devolucion,
    this.puedeEditarCobranza = false,
    this.historial = const [],
  });

  factory CobroCashea.deServidor(Map<String, dynamic> m) {
    final c = aMapa(m['cliente']);
    final monto = aNum(m['monto']).toDouble();
    final inicial = aNum(m['inicial']).toDouble();
    final financiado = aNum(m['financiado']).toDouble();
    final iniEx = aNum(m['inicial_exacto']) > 0 ? aNum(m['inicial_exacto']).toDouble() : inicial;
    final iniPct = aNum(m['inicial_pct']) > 0 ? aNum(m['inicial_pct']).toDouble() : (monto > 0 ? r7((iniEx / monto) * 100) : 40.0);
    final finPct = aNum(m['financiado_pct']) > 0 ? aNum(m['financiado_pct']).toDouble() : r7(100 - iniPct);
    return CobroCashea(
      id: aInt(m['id']),
      estado: aTexto(m['estado']),
      estadoNombre: aTexto(m['estado_nombre']),
      clienteId: aInt(c['id']),
      clienteNombre: aTexto(c['nombre']),
      clienteRif: aTexto(c['rif']),
      clienteTelefono: aTexto(c['telefono']),
      vendedor: aTexto(m['vendedor']),
      esMio: m['es_mio'] != false,
      modalidad: aTexto(m['modalidad']),
      deuda: aNum(m['deuda']).toDouble(),
      monto: monto,
      inicial: inicial,
      inicialExacto: iniEx,
      inicialModo: aTexto(m['inicial_modo']).isNotEmpty ? aTexto(m['inicial_modo']) : 'pct',
      inicialPct: iniPct,
      financiado: financiado,
      financiadoPct: finPct,
      facturas: [for (final f in aListaDeMapas(m['facturas'])) (numero: aTexto(f['numero']), monto: aNum(f['monto']).toDouble())],
      orden: aTexto(m['orden']),
      motivo: aTexto(m['motivo']),
      nota: aTexto(m['nota']),
      creado: aTexto(m['creado']),
      registro: aInt(m['registro']) > 0 ? aInt(m['registro']) : null,
      registroEstado: aTexto(m['registro_estado']),
      pago: m['pago'] is Map ? PagoCobroCashea.deServidor(aMapa(m['pago'])) : null,
      tasaBcv: m['tasa_bcv'] == null ? null : aNum(m['tasa_bcv']).toDouble(),
      inicialBs: m['inicial_bs'] == null ? null : aNum(m['inicial_bs']).toDouble(),
      puedeAnular: aBool(m['puede_anular']),
      fotosExistentes: aInt(m['fotos_existentes']),
      devolucion: m['devolucion'] is Map ? DevolucionCashea.deServidor(aMapa(m['devolucion'])) : null,
      puedeEditarCobranza: aBool(m['puede_editar_cobranza']),
      historial: [for (final h in aListaDeMapas(m['historial'])) CambioHistorialCashea.deServidor(h)],
    );
  }

  final int id;
  final String estado;
  final String estadoNombre;
  final int clienteId;
  final String clienteNombre;
  final String clienteRif;
  final String clienteTelefono;
  final String vendedor;
  final bool esMio;

  /// `completo` o `abono`.
  final String modalidad;
  final double deuda;
  final double monto;
  final double inicial;
  final double inicialExacto;
  final String inicialModo;
  final double inicialPct;
  final double financiado;
  final double financiadoPct;
  final List<({String numero, double monto})> facturas;
  final String orden;
  final String motivo;
  final String nota;
  final String creado;

  /// El id del cobro en CxC2, ya registrado.
  final int? registro;

  /// En qué va ese cobro en CxC2 (`registrado`, `verificado`, `procesado`…).
  final String registroEstado;
  final PagoCobroCashea? pago;
  final double? tasaBcv;
  final double? inicialBs;
  final bool puedeAnular;
  final int fotosExistentes;
  final DevolucionCashea? devolucion;
  final bool puedeEditarCobranza;
  final List<CambioHistorialCashea> historial;

  bool get esAbono => modalidad == 'abono';
  bool get devueltoActivo => devolucion?.activa == true;
  bool get puedeCorregirDevuelto => devueltoActivo && (devolucion?.puedeEditar == true);
}

/// El estado de las pantallas del cobro por Cashea.
class CobroCasheaEstado extends ChangeNotifier {
  CobroCasheaEstado({required this.api, this.conv = 0, InicioCashea? inicio}) : _inicio = inicio {
    if (inicio != null) _inicioEn = DateTime.now();
  }

  final Api api;

  /// El grupo donde se abrió «Registrar un cobro» (0, en «Tú»): el servidor lo anota al iniciar.
  final int conv;

  static const _raiz = '/cobro-cashea';

  InicioCashea? _inicio;
  DateTime? _inicioEn;
  InicioCashea? get inicio => _inicio;
  int get financia => _inicio?.financia ?? 60;
  int get paga => 100 - financia;
  double get inicialMinPct => _inicio?.inicialMinPct ?? 40;
  double get inicialMaxPct => _inicio?.inicialMaxPct ?? 90;
  int get dias => _inicio?.dias ?? 60;
  bool get tasaOk => _inicio?.tasaOk ?? false;
  double get tasa => tasaOk ? _inicio!.tasa : 0;

  // ── Los clientes ──
  List<ClienteCashea>? clientes;
  DateTime? _clientesEn;
  String q = '';

  // ── El cliente elegido ──
  DetalleClienteCashea? cliente;

  /// Las facturas elegidas, en el orden en que se tocaron. Ninguna viene marcada.
  final elegidas = <String>[];

  /// Mantener presionada una factura entra aquí: cada toque suma o quita.
  bool varias = false;

  /// `completo` o `abono`.
  String modo = 'completo';

  /// Lo que se teclea del abono en CADA factura (17 nov 2026, Jesús: «si selecciono varias facturas pero quiero abonar
  /// una cantidad específica en cada una»). Se guarda por factura: quitarla y volverla a poner no lo pierde.
  final montos = <String, String>{};

  /// Selector de inicial en el paso de elegir facturas (`40 % | 50 % | 60 % | Otro`).
  EstadoInicialCashea iniCliente = EstadoInicialCashea();

  /// Selector de inicial al registrar o corregir el cobro (`40 % | 50 % | 60 % | Otro`).
  EstadoInicialCashea iniPago = EstadoInicialCashea();

  /// ¿Ya se pidió «¿Desea iniciar el proceso…?»?
  bool confirmar = false;

  // ── El proceso ──
  CobroCashea? cobro;

  // ── La inicial ──
  String? metodo;
  String? banco;
  String ref = '';
  String nota = '';
  String fechaPago = '';
  final fotos = <File>[];

  /// El id de CxC2 del cobro recién registrado o corregido.
  int? registro;

  /// Si el paso final viene de corregir un cobro devuelto por CxC.
  bool corregido = false;
  String mensajeExito = '';
  Map<String, dynamic>? fichaActualizada;

  bool enviando = false;

  void cambio() => notifyListeners();

  // ── Red ──

  /// ¿El servidor sabe del cobro por Cashea y quien mira puede usarlo? Un 404 es un servidor de antes, un 403 alguien sin
  /// permiso de cobros en CxC2, y sin red tampoco se ofrece: en los tres, null y el botón no sale.
  static Future<InicioCashea?> consultar(Api api) async {
    try {
      return InicioCashea.deServidor(await api.get('$_raiz/datos', query: {'accion': 'inicio'}));
    } on ApiError {
      return null;
    }
  }

  Future<Map<String, dynamic>> _datos(String accion, [Map<String, String> mas = const {}]) async =>
      exigirExito(await api.get('$_raiz/datos', query: {'accion': accion, ...mas}));

  static String _mensaje(ApiError e, String siNo) => e.sinRed ? '${e.avisoCorto}. Inténtalo otra vez.' : (e.mensaje.isEmpty ? siNo : e.mensaje);

  /// Lo de arriba (reglas, tasa, cuentas, abiertos), otra vez si pasaron 20 s. Devuelve el error, o null.
  Future<String?> preparar({bool forzar = false}) async {
    final en = _inicioEn;
    if (_inicio != null && !forzar && en != null && DateTime.now().difference(en) < const Duration(seconds: 20)) return null;
    try {
      final r = await api.get('$_raiz/datos', query: {'accion': 'inicio'});
      final i = InicioCashea.deServidor(exigirExito(r));
      if (i == null) return 'No se pudo abrir el cobro por Cashea.';
      _inicio = i;
      _inicioEn = DateTime.now();
      notifyListeners();
      return null;
    } on ApiError catch (e) {
      return _mensaje(e, 'No se pudo abrir el cobro por Cashea.');
    }
  }

  /// Los clientes que pueden pagar con Cashea, otra vez si pasó un minuto.
  Future<String?> cargarClientes({bool forzar = false}) async {
    final en = _clientesEn;
    if (clientes != null && !forzar && en != null && DateTime.now().difference(en) < const Duration(minutes: 1)) return null;
    try {
      final r = await _datos('clientes');
      clientes = [for (final c in aListaDeMapas(r['clientes'])) ClienteCashea.deServidor(c)];
      _clientesEn = DateTime.now();
      notifyListeners();
      return null;
    } on ApiError catch (e) {
      return _mensaje(e, 'No se pudieron cargar los clientes.');
    }
  }

  /// Lo que cambió (un proceso que empezó o se cerró): las listas se piden otra vez.
  void olvidarListas() {
    _clientesEn = null;
    _inicioEn = null;
  }

  /// Los clientes que coinciden con lo buscado (nombre, empresa, RIF o teléfono, sin acentos), como la web.
  List<ClienteCashea> get vistos {
    final todos = clientes ?? const <ClienteCashea>[];
    final b = sinAcentos(q.trim());
    if (b.isEmpty) return todos;
    return [
      for (final c in todos)
        if (sinAcentos([c.nombre, c.empresa, c.rif, c.telefono].join(' ')).contains(b)) c
    ];
  }

  /// Abre un cliente. Si ya tiene un proceso abierto, lo abre a él (`cobro` queda puesto y `cliente` no).
  Future<({String? error, bool abrioCobro})> abrirCliente(int id) async {
    try {
      final r = await _datos('cliente', {'id': '$id'});
      final c = DetalleClienteCashea.deServidor(aMapa(r['cliente']));
      if (c.abierto != null) {
        final error = await verCobro(c.abierto!);
        return (error: error, abrioCobro: error == null);
      }
      if (c.facturas.isEmpty) {
        olvidarListas();
        return (error: 'Este cliente ya no tiene facturas en bolívares vencidas hace más de $dias días.', abrioCobro: false);
      }
      cliente = c;
      elegidas.clear();
      varias = false;
      modo = 'completo';
      montos.clear();
      iniCliente = EstadoInicialCashea(modo: '${inicialMinPct.round()}', tipo: 'pct', valor: '');
      confirmar = false;
      notifyListeners();
      return (error: null, abrioCobro: false);
    } on ApiError catch (e) {
      return (error: _mensaje(e, 'No se pudo abrir el cliente.'), abrioCobro: false);
    }
  }

  /// Un proceso, como está ahora en el servidor. Con [reiniciar] en false no se borra lo que ya se llenó de la inicial
  /// (al fallar el registro con la orden ya guardada, el formulario sigue con lo suyo).
  Future<String?> verCobro(int id, {bool reiniciar = true}) async {
    try {
      final r = await _datos('ver', {'id': '$id'});
      cobro = CobroCashea.deServidor(aMapa(r['cobro']));
      if (reiniciar && cobro!.estado == 'exitoso' && cobro!.registro == null) reiniciarPago();
      notifyListeners();
      return null;
    } on ApiError catch (e) {
      return _mensaje(e, 'Este cliente ya tiene un cobro por Cashea abierto de otro vendedor.');
    }
  }

  /// «Ver qué compró» de una factura del cliente (`CobroFormulario::contenidoDeFactura`, la hoja del cobro del chat).
  Future<Map<String, dynamic>> factura(int clienteId, String numero) => _datos('factura', {'cliente': '$clienteId', 'numero': numero});

  // ── Las facturas y el monto ──

  List<FacturaCashea> get marcadas => [
        for (final f in cliente?.facturas ?? const <FacturaCashea>[])
          if (elegidas.contains(f.numero)) f
      ];

  double get sumaMarcadas => r2(marcadas.fold<double>(0, (a, f) => a + f.disponible));

  /// Lo que abona a esa factura, como se tecleó.
  double montoDe(String numero) => leerMonto(montos[numero]);

  /// La única factura elegida (su abono va en el campo grande de la tarjeta), o null.
  FacturaCashea? get unica {
    final m = marcadas;
    return m.length == 1 ? m.first : null;
  }

  /// Abono con varias facturas: un campo en cada una.
  bool get porFactura => modo == 'abono' && marcadas.length > 1;

  /// ¿Ya se escribió algo en alguna de las elegidas? Antes, no se enseña ningún error.
  bool get algoEscrito => marcadas.any((f) => (montos[f.numero] ?? '').trim().isNotEmpty);

  /// ¿Lo de esa factura pasa de lo que le queda?
  bool pasaDe(FacturaCashea f) => montoDe(f.numero) > f.disponible + 0.005;

  double get montoElegido => modo == 'completo' ? sumaMarcadas : r2(marcadas.fold<double>(0, (a, f) => a + montoDe(f.numero)));

  /// Cálculo exacto de la inicial elegida en el paso del cliente.
  CalculoInicialCashea get calculoCliente => calcularInicialCashea(
        montoElegido,
        iniCliente,
        minPct: inicialMinPct,
        maxPct: inicialMaxPct,
        tasa: tasa,
      );

  /// Por qué todavía no se puede iniciar, o '' (los textos de la web y de `CobroCashea::iniciar`).
  String get errorMonto {
    final m = marcadas;
    if (m.isEmpty) return 'Elige al menos una factura.';
    if (modo == 'abono') {
      final varias = m.length > 1;
      for (final f in m) {
        final x = montoDe(f.numero);
        if (x <= 0) return varias ? 'Escribe cuánto abona a la factura ${f.numero}.' : 'Escribe cuánto va a abonar.';
        if (pasaDe(f)) {
          return varias
              ? 'A la factura ${f.numero} no se le puede abonar más de ${_usd(f.disponible)}.'
              : 'No puede pasar de lo que queda de la factura: ${_usd(f.disponible)}.';
        }
      }
    }
    final calc = calculoCliente;
    if (!calc.valido) return calc.motivo.isEmpty ? 'El monto es muy pequeño para Cashea.' : calc.motivo;
    if (calc.inicial <= 0 || calc.financiado <= 0) return 'El monto es muy pequeño para Cashea.';
    return '';
  }

  /// El reparto de lo que se va a cobrar ahora, sobre la suma (0 si todavía no vale).
  ({double monto, double inicial, double financiado}) get partes {
    if (errorMonto.isNotEmpty) return (monto: 0, inicial: 0, financiado: 0);
    final c = calculoCliente;
    return (monto: c.monto, inicial: c.inicial, financiado: c.financiado);
  }

  /// Un toque: SOLO esa factura (o ninguna, si ya era la única); en modo «varias», la suma o la quita.
  void tocarFactura(String numero) {
    if (varias) {
      alternar(numero);
      return;
    }
    final unica = elegidas.length == 1 && elegidas.first == numero;
    elegidas
      ..clear()
      ..addAll(unica ? const [] : [numero]);
    confirmar = false;
    notifyListeners();
  }

  /// Mantenerla presionada: entra al modo de varias y la suma (o la quita).
  void presionarFactura(String numero) {
    varias = true;
    alternar(numero);
  }

  void alternar(String numero) {
    if (!elegidas.remove(numero)) elegidas.add(numero);
    confirmar = false;
    notifyListeners();
  }

  void cambiarVarias() {
    varias = !varias;
    notifyListeners();
  }

  void ponerModo(String m) {
    if (modo == m) return;
    modo = m;
    confirmar = false;
    notifyListeners();
  }

  /// Lo que abona a [numero].
  void ponerMontoDe(String numero, String t) {
    montos[numero] = t;
    confirmar = false;
    notifyListeners();
  }

  /// «Todo»: lo que le queda a esa factura.
  void abonarTodo(FacturaCashea f) => ponerMontoDe(f.numero, formatoMonto(r2(f.disponible)));

  void pedirConfirmacion(bool si) {
    confirmar = si;
    notifyListeners();
  }

  // ── Los pasos que cambian el proceso ──

  Future<String?> _cambiar(String ruta, Map<String, String> campos, String siNo, {void Function(Map<String, dynamic> cuerpo)? alFallar}) async {
    if (enviando) return null;
    enviando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.post(ruta, campos));
      cobro = CobroCashea.deServidor(aMapa(r['cobro']));
      olvidarListas();
      return null;
    } on ApiError catch (e) {
      final cuerpo = e.cuerpo;
      if (cuerpo != null) alFallar?.call(cuerpo);
      return _mensaje(e, siNo);
    } finally {
      enviando = false;
      notifyListeners();
    }
  }

  /// «Sí, iniciar». Si el cliente ya tiene un proceso abierto, el servidor lo dice con `abierto` y se abre ese (el error
  /// vuelve igual, para avisarlo).
  Future<({String? error, bool abrioOtro})> iniciar() async {
    final c = cliente;
    if (c == null || errorMonto.isNotEmpty) return (error: errorMonto.isEmpty ? 'Elige al menos una factura.' : errorMonto, abrioOtro: false);
    int? abierto;
    final error = await _cambiar(
      '$_raiz/iniciar',
      {
        'contact_id': '${c.id}',
        'modalidad': modo,
        // El abono dice cuánto va a cada factura (`montos[<factura>]`, servidor 8759fbb4); el servidor suma y, si todas van
        // completas, lo guarda como pago completo.
        if (modo == 'abono')
          for (final f in marcadas) 'montos[${f.numero}]': montoDe(f.numero).toStringAsFixed(2),
        for (var i = 0; i < marcadas.length; i++) 'facturas[$i]': marcadas[i].numero,
        ...camposInicialParaServidor(
          iniCliente,
          minPct: inicialMinPct,
          maxPct: inicialMaxPct,
          montoRef: montoElegido,
          tasa: tasa,
        ),
        if (iniCliente.modo == 'otro' && iniCliente.tipo == 'bs' && tasa > 0) 'tasa': numeroParaServidor(tasa, 6),
        'origen': 'chat',
        'conv': conv > 0 ? '$conv' : '',
      },
      'No se pudo iniciar.',
      alFallar: (cuerpo) => abierto = aInt(cuerpo['abierto']) > 0 ? aInt(cuerpo['abierto']) : null,
    );
    if (error == null) {
      confirmar = false;
      if (cobro != null) iniPago = estadoInicialDesdeCobro(cobro!, minPct: inicialMinPct);
      return (error: null, abrioOtro: false);
    }
    if (abierto != null && await verCobro(abierto!) == null) return (error: error, abrioOtro: true);
    return (error: error, abrioOtro: false);
  }

  /// «No se pudo» ([anular] false) o «Anular el cobro», con el motivo.
  Future<String?> cerrar({required bool anular, required String motivo}) async {
    final k = cobro;
    if (k == null) return null;
    final m = motivo.trim();
    if (m.isEmpty) return anular ? 'Escribe por qué se anula.' : 'Escribe qué pasó.';
    return _cambiar('$_raiz/${k.id}/${anular ? 'anular' : 'no-exitoso'}', {'motivo': m}, 'No se pudo guardar.');
  }

  // ── La orden y la inicial ──
  // 17 nov 2026 (contrato 5033f305): tras el QR, «Salió en Cashea» lleva el N.º de orden y la inicial juntos (`/autorizar` =
  // exitoso + registrar; el servidor revisa el pago ANTES de guardar la orden). El cobro sigue el proceso normal: queda
  // «Registrado» en CxC2 y cobranza (Lismaury) lo verifica y lo procesa; en efectivo, Administración lo recibe primero (el
  // usuario lo corrigió ese mismo día: no se procesa solo). Un proceso que ya salió en Cashea (de antes, o porque falló
  // después de guardar la orden) solo pide la inicial (`/registrar`).

  /// El N.º de orden de Cashea, como se teclea (solo mientras el proceso está «iniciado»).
  String orden = '';

  /// Lo que dijo el servidor al registrar: si el cobro quedó procesado y, si no, por qué (el efectivo por recibir).
  bool procesado = false;
  String aviso = '';

  /// ¿La orden y la inicial (`/autorizar`) o solo la inicial (`/registrar`)?
  bool get conOrden => cobro?.estado == 'iniciado';

  void reiniciarPago() {
    orden = '';
    procesado = false;
    corregido = false;
    mensajeExito = '';
    fichaActualizada = null;
    aviso = '';
    metodo = null;
    final ultimo = _inicio?.ultimoBanco ?? '';
    banco = ultimo.isNotEmpty && (_inicio?.bancos.contains(ultimo) ?? false) ? ultimo : null;
    ref = '';
    nota = '';
    fechaPago = '';
    fotos.clear();
    registro = null;
    iniPago = cobro == null
        ? EstadoInicialCashea(modo: '${inicialMinPct.round()}', tipo: 'pct', valor: '')
        : estadoInicialDesdeCobro(cobro!, minPct: inicialMinPct);
  }

  /// Prepara la edición de un cobro por Cashea devuelto por Cobranza (`POST /cobro-cashea/{id}/corregir`).
  void prepararCorreccion(CobroCashea k) {
    cobro = k;
    orden = k.orden;
    procesado = false;
    corregido = false;
    mensajeExito = '';
    fichaActualizada = null;
    aviso = '';
    final pg = k.pago;
    metodo = pg != null && pg.metodo.isNotEmpty ? pg.metodo : 'transferencia';
    banco = pg != null && pg.banco.isNotEmpty ? pg.banco : (_inicio?.ultimoBanco.isNotEmpty == true ? _inicio!.ultimoBanco : null);
    ref = pg?.ref ?? '';
    nota = k.nota;
    final hoyIso = DateTime.now();
    final hoyStr = '${hoyIso.year}-${'${hoyIso.month}'.padLeft(2, '0')}-${'${hoyIso.day}'.padLeft(2, '0')}';
    fechaPago = pg != null && pg.fecha.length >= 10 ? pg.fecha.substring(0, 10) : hoyStr;
    fotos.clear();
    registro = k.registro;
    iniPago = estadoInicialDesdeCobro(k, minPct: inicialMinPct);
    notifyListeners();
  }

  double get tasaParaPago {
    final k = cobro;
    if (k != null && k.pago != null && k.pago!.tasa > 0 && k.devueltoActivo) return k.pago!.tasa;
    if (tasa > 0) return tasa;
    return k?.tasaBcv ?? 0;
  }

  CalculoInicialCashea get calculoPago => calcularInicialCashea(
        cobro?.monto ?? 0,
        iniPago,
        minPct: inicialMinPct,
        maxPct: inicialMaxPct,
        tasa: tasaParaPago,
      );

  double get inicialBs => cobro == null ? 0 : calculoPago.bs;

  /// Por qué todavía no se puede registrar, o ''.
  String get errorPago {
    if (conOrden && !ordenCasheaValida.hasMatch(orden.replaceAll(RegExp(r'\s+'), ''))) {
      return 'Escribe el número de orden de Cashea: solo números, 9 o más.';
    }
    if (!tasaOk) return _inicio?.sinTasa ?? 'No hay tasa BCV de hoy.';
    final calc = calculoPago;
    if (!calc.valido) return calc.motivo;
    if (metodo == null) return 'Elige cómo pagó la inicial.';
    if (metodo == 'transferencia') {
      if (banco == null) return 'Elige la cuenta donde entró.';
      if (!RegExp(r'^\d{6,12}$').hasMatch(ref)) return 'La referencia son de 6 a 12 dígitos.';
    }
    if (fotos.isEmpty) return metodo == 'efectivo_bs' ? 'Falta la foto de los billetes o del recibo.' : 'Falta la foto del comprobante.';
    return '';
  }

  /// Por qué todavía no se puede guardar la corrección de un cobro devuelto, o ''.
  String get errorCorregir {
    final k = cobro;
    if (k == null) return 'No hay cobro para corregir.';
    if (!ordenCasheaValida.hasMatch(orden.replaceAll(RegExp(r'\s+'), ''))) {
      return 'Escribe el número de orden de Cashea: solo números, 9 o más.';
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(fechaPago)) {
      return 'Elige la fecha en que pagó la inicial.';
    }
    final calc = calculoPago;
    if (!calc.valido) return calc.motivo;
    if (metodo == null) return 'Elige cómo pagó la inicial.';
    if (metodo == 'transferencia') {
      if (banco == null || banco!.isEmpty) return 'Elige la cuenta donde entró.';
      if (!RegExp(r'^\d{6,12}$').hasMatch(ref)) return 'La referencia son de 6 a 12 dígitos.';
    }
    if (fotos.isEmpty && k.fotosExistentes <= 0) {
      return metodo == 'efectivo_bs' ? 'Falta la foto de los billetes o del recibo.' : 'Falta la foto del comprobante.';
    }
    return '';
  }

  int get maxFotos => _inicio?.maxFotos ?? 5;

  /// Agrega fotos o PDF (hasta [maxFotos], de 5 MB como mucho). Devuelve el aviso de lo que no entró, o null.
  String? agregarFotos(List<File> nuevas) {
    String? aviso;
    for (final f in nuevas) {
      if (fotos.length >= maxFotos) {
        aviso = 'Como máximo $maxFotos fotos.';
        break;
      }
      if (!RegExp(r'\.(jpe?g|png|webp|heic|heif|pdf)$').hasMatch(f.path.toLowerCase())) {
        aviso = 'Solo fotos o PDF.';
        continue;
      }
      if ((f.existsSync() ? f.lengthSync() : 0) > 5242880) {
        aviso = 'Esa foto pesa más de 5 MB.';
        continue;
      }
      fotos.add(f);
    }
    notifyListeners();
    return aviso;
  }

  void quitarFoto(int i) {
    if (i >= 0 && i < fotos.length) fotos.removeAt(i);
    notifyListeners();
  }

  /// «Registrar el cobro»: la orden y la inicial (o solo la inicial), con su comprobante. La tasa va tal cual llegó:
  /// si cambió, el servidor lo dice y se vuelve a pedir el inicio. Si falla, se pide `ver`: la orden pudo quedar guardada
  /// aunque el cobro no, y entonces el proceso ya es «Exitoso» y el formulario pasa a solo la inicial.
  Future<String?> registrar() async {
    final k = cobro;
    if (k == null || enviando) return null;
    final falta = errorPago;
    if (falta.isNotEmpty) return falta;
    final autorizar = conOrden;
    enviando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.enviarConFotos(
        '$_raiz/${k.id}/${autorizar ? 'autorizar' : 'registrar'}',
        campos: {
          if (autorizar) 'orden': orden.replaceAll(RegExp(r'\s+'), ''),
          'metodo': metodo!,
          'banco': metodo == 'transferencia' ? banco ?? '' : '',
          'ref': metodo == 'transferencia' ? ref : '',
          'tasa': numeroParaServidor(tasa, 6),
          'nota': nota.trim(),
          ...camposInicialParaServidor(
            iniPago,
            minPct: inicialMinPct,
            maxPct: inicialMaxPct,
            montoRef: k.monto,
            tasa: tasa,
          ),
        },
        fotos: List.of(fotos),
        nombres: [for (final f in fotos) f.uri.pathSegments.isEmpty ? 'comprobante.jpg' : f.uri.pathSegments.last],
      ));
      registro = aInt(r['registro']) > 0 ? aInt(r['registro']) : null;
      procesado = aBool(r['procesado']);
      corregido = false;
      mensajeExito = aTexto(r['msg']);
      fichaActualizada = r['ficha'] is Map<String, dynamic> ? r['ficha'] as Map<String, dynamic> : null;
      aviso = aTexto(r['aviso']);
      if (r['cobro'] is Map) cobro = CobroCashea.deServidor(aMapa(r['cobro']));
      olvidarListas();
      return null;
    } on ApiError catch (e) {
      if (RegExp('tasa', caseSensitive: false).hasMatch(e.mensaje)) await preparar(forzar: true);
      if (autorizar && !e.sinRed) await verCobro(k.id, reiniciar: false);
      return _mensaje(e, 'No se pudo registrar.');
    } finally {
      enviando = false;
      notifyListeners();
    }
  }

  /// Guarda las correcciones de un cobro por Cashea devuelto por Cobranza (`POST /cobro-cashea/{id}/corregir`).
  Future<String?> corregir() async {
    final k = cobro;
    if (k == null || enviando) return null;
    final falta = errorCorregir;
    if (falta.isNotEmpty) return falta;
    enviando = true;
    notifyListeners();
    final campos = <String, String>{
      'orden': orden.replaceAll(RegExp(r'\s+'), ''),
      'fecha': fechaPago,
      'metodo': metodo!,
      'banco': metodo == 'transferencia' ? banco ?? '' : '',
      'ref': metodo == 'transferencia' ? ref : '',
      'nota': nota.trim(),
      ...camposInicialParaServidor(
        iniPago,
        minPct: inicialMinPct,
        maxPct: inicialMaxPct,
        montoRef: k.monto,
        tasa: tasaParaPago,
      ),
    };
    try {
      final raw = fotos.isNotEmpty
          ? await api.enviarConFotos(
              '$_raiz/${k.id}/corregir',
              campos: campos,
              fotos: List.of(fotos),
              nombres: [for (final f in fotos) f.uri.pathSegments.isEmpty ? 'comprobante.jpg' : f.uri.pathSegments.last],
            )
          : await api.post('$_raiz/${k.id}/corregir', campos);
      final r = exigirExito(raw);
      registro = aInt(r['registro']) > 0 ? aInt(r['registro']) : k.registro;
      corregido = true;
      procesado = false;
      mensajeExito = aTexto(r['msg']);
      fichaActualizada = r['ficha'] is Map<String, dynamic> ? r['ficha'] as Map<String, dynamic> : null;
      if (r['cobro'] is Map) cobro = CobroCashea.deServidor(aMapa(r['cobro']));
      olvidarListas();
      return null;
    } on ApiError catch (e) {
      return _mensaje(e, 'No se pudo guardar la corrección.');
    } finally {
      enviando = false;
      notifyListeners();
    }
  }
}

String _usd(double n) => '\$${formatoMonto(n)}';
