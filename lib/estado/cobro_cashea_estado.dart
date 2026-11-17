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

/// Lo mismo que `CobroCashea::partes()`: Cashea el [financia] % redondeado a céntimos y el cliente el resto.
({double monto, double inicial, double financiado}) partesCashea(double monto, int financia) {
  final m = r2(monto < 0 ? 0 : monto);
  final financiado = r2(m * financia / 100);
  return (monto: m, inicial: r2(m - financiado), financiado: financiado);
}

/// `datos?accion=inicio`: las reglas, la tasa BCV de hoy, las cuentas y los procesos abiertos de quien mira.
class InicioCashea {
  InicioCashea({
    required this.dias,
    required this.financia,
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

/// Un proceso de cobro por Cashea (`cobro` de cada respuesta). Qué pantalla toca lo dice [estado]: `iniciado` → el QR y
/// luego la orden o «no se pudo»; `exitoso` → registrar; `registrado` → el resumen; `no_exitoso` o `anulado` → cerrado.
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
    required this.financiado,
    this.facturas = const [],
    this.orden = '',
    this.motivo = '',
    this.creado = '',
    this.registro,
    this.registroEstado = '',
    this.pago,
    this.tasaBcv,
    this.inicialBs,
    this.puedeAnular = false,
  });

  factory CobroCashea.deServidor(Map<String, dynamic> m) {
    final c = aMapa(m['cliente']);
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
      monto: aNum(m['monto']).toDouble(),
      inicial: aNum(m['inicial']).toDouble(),
      financiado: aNum(m['financiado']).toDouble(),
      facturas: [for (final f in aListaDeMapas(m['facturas'])) (numero: aTexto(f['numero']), monto: aNum(f['monto']).toDouble())],
      orden: aTexto(m['orden']),
      motivo: aTexto(m['motivo']),
      creado: aTexto(m['creado']),
      registro: aInt(m['registro']) > 0 ? aInt(m['registro']) : null,
      registroEstado: aTexto(m['registro_estado']),
      pago: m['pago'] is Map ? PagoCobroCashea.deServidor(aMapa(m['pago'])) : null,
      tasaBcv: m['tasa_bcv'] == null ? null : aNum(m['tasa_bcv']).toDouble(),
      inicialBs: m['inicial_bs'] == null ? null : aNum(m['inicial_bs']).toDouble(),
      puedeAnular: aBool(m['puede_anular']),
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
  final double financiado;
  final List<({String numero, double monto})> facturas;
  final String orden;
  final String motivo;
  final String creado;

  /// El id del cobro en CxC2, ya registrado.
  final int? registro;

  /// En qué va ese cobro en CxC2 (`registrado`, `verificado`, `procesado`…).
  final String registroEstado;
  final PagoCobroCashea? pago;
  final double? tasaBcv;
  final double? inicialBs;
  final bool puedeAnular;

  bool get esAbono => modalidad == 'abono';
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

  /// ¿Ya se pidió «¿Desea iniciar el proceso…?»?
  bool confirmar = false;

  // ── El proceso ──
  CobroCashea? cobro;

  // ── La inicial ──
  String? metodo;
  String? banco;
  String ref = '';
  String nota = '';
  final fotos = <File>[];

  /// El id de CxC2 del cobro recién registrado.
  int? registro;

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

  /// Por qué todavía no se puede iniciar, o '' (los textos de la web y de `CobroCashea::iniciar`).
  String get errorMonto {
    final m = marcadas;
    if (m.isEmpty) return 'Elige al menos una factura.';
    if (modo == 'completo') return '';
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
    final p = partesCashea(montoElegido, financia);
    if (p.inicial <= 0 || p.financiado <= 0) return 'El monto es muy pequeño para Cashea.';
    return '';
  }

  /// El 40/60 de lo que se va a cobrar ahora, sobre la suma (0 si todavía no vale).
  ({double monto, double inicial, double financiado}) get partes => partesCashea(errorMonto.isEmpty ? montoElegido : 0, financia);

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
        'origen': 'chat',
        'conv': conv > 0 ? '$conv' : '',
      },
      'No se pudo iniciar.',
      alFallar: (cuerpo) => abierto = aInt(cuerpo['abierto']) > 0 ? aInt(cuerpo['abierto']) : null,
    );
    if (error == null) {
      confirmar = false;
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
    aviso = '';
    metodo = null;
    final ultimo = _inicio?.ultimoBanco ?? '';
    banco = ultimo.isNotEmpty && (_inicio?.bancos.contains(ultimo) ?? false) ? ultimo : null;
    ref = '';
    nota = '';
    fotos.clear();
    registro = null;
  }

  double get inicialBs => cobro == null ? 0 : r2(cobro!.inicial * tasa);

  /// Por qué todavía no se puede registrar, o ''.
  String get errorPago {
    if (conOrden && !ordenCasheaValida.hasMatch(orden.replaceAll(RegExp(r'\s+'), ''))) {
      return 'Escribe el número de orden de Cashea: solo números, 9 o más.';
    }
    if (!tasaOk) return _inicio?.sinTasa ?? 'No hay tasa BCV de hoy.';
    if (metodo == null) return 'Elige cómo pagó la inicial.';
    if (metodo == 'transferencia') {
      if (banco == null) return 'Elige la cuenta donde entró.';
      if (!RegExp(r'^\d{6,12}$').hasMatch(ref)) return 'La referencia son de 6 a 12 dígitos.';
    }
    if (fotos.isEmpty) return metodo == 'efectivo_bs' ? 'Falta la foto de los billetes o del recibo.' : 'Falta la foto del comprobante.';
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
        },
        fotos: List.of(fotos),
        nombres: [for (final f in fotos) f.uri.pathSegments.isEmpty ? 'comprobante.jpg' : f.uri.pathSegments.last],
      ));
      registro = aInt(r['registro']) > 0 ? aInt(r['registro']) : null;
      procesado = aBool(r['procesado']);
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
}

String _usd(double n) => '\$${formatoMonto(n)}';
