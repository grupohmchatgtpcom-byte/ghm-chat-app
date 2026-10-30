import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/montos.dart';
import '../modelos/util.dart';
import 'cobro_estado.dart' show ClienteCobro;

// «Solicitar descuento» (27 oct 2026, el usuario: «ya falta algo, la herramienta de solicitud de descuento»): la
// pantalla del iframe de la web (`cxc2/descuento_chat.blade.php`) contra los MISMOS métodos de
// `DescuentoChatController`, montados con el token en `routes/chat_app.php` (`descuento/*`). Guarda con el
// «Registrar Descuento» de CxC2 (`App\Cxc2\DescuentoDelChat`), que vuelve a validarlo todo. Las cuentas que el
// servidor no le dice a la pantalla (`rebajaDe`, `calculo`, `leerPct`) son las de la web, copiadas tal cual: la
// rebaja por producto está en TRES sitios (`Cxc2Controller::descuentoDeFactura`, la web del chat y el modal de CxC2)
// y este es el cuarto. Si cambia en uno, cambia en todos.

/// El motivo es obligatorio desde el chat (`DescuentoDelChat::MOTIVO_MIN`): quien verifica no estuvo con el cliente.
const motivoMinDescuento = 5;

/// El título de cada paso (`TITULOS` de la web).
const titulosDescuento = {1: '¿A qué cliente?', 2: '¿Qué factura?', 3: '¿Cuánto descuento?', 4: 'Revisa y envía'};

/// Redondeo a 4 decimales como `r4` de la web.
double r4(double n) => ((n + 2.220446049250313e-16) * 10000).round() / 10000;

/// Un porcentaje como se teclea: «12,5» o «12.5». No lleva miles (`leerPct` de la web, con su `parseFloat`: se
/// queda con lo que se lee como número desde el principio).
double leerPct(String? t) {
  final s = (t ?? '').replaceAll(RegExp(r'[^\d.,]'), '').replaceFirst(',', '.');
  final n = double.tryParse(RegExp(r'^\d*(\.\d*)?').stringMatch(s) ?? '');
  return n != null && n.isFinite && n > 0 ? r2(n) : 0;
}

/// «12,5 %» (`pctTxt` de la web); con [decimales], hasta esos (el recibo del general lleva 4).
String pctTexto(double n, {int decimales = 2}) => '${decimales == 2 ? cantidad(n) : _sinCerosDeMas(n, decimales)} %';

/// El % del descuento GENERAL lleva hasta 5 decimales, cortados y no redondeados (30 oct 2026, Marcos: «hasta 4 o 5
/// decimales sin hacer aproximación para que me dé el monto exacto»; `PCT_DEC` de la web, d124f311). Con 2, en una
/// factura de $5.000 cada 0,01 % salta $0,50 y no se llega al céntimo. El % por producto sigue con 2: el servidor lo
/// redondea a 2 en `storeDescuento`.
const pctDecimales = 5;

/// Lo tecleado hasta el quinto decimal, sin redondear (`cortarPct` de la web). Se corta en el TEXTO: 12.2545 × 1e5 da
/// 1225449,99… en coma flotante.
String cortarPct(String? t) {
  final s = (t ?? '').replaceAll(RegExp(r'[^\d.,]'), '').replaceFirst(',', '.');
  final m = RegExp(r'^(\d*)(?:\.(\d*))?').firstMatch(s)!;
  final dec = m.group(2);
  return '${m.group(1)}${dec == null ? '' : '.${dec.length > pctDecimales ? dec.substring(0, pctDecimales) : dec}'}';
}

/// El % del descuento general (`leerPctGeneral` de la web): hasta 5 decimales, cortados.
double leerPctGeneral(String? t) {
  final n = double.tryParse(cortarPct(t));
  return n != null && n.isFinite && n > 0 ? n : 0;
}

/// El % general para su caja: «12,25451», sin miles ni ceros de más (`pctCampo` de la web).
String pctCampo(double n) => _sinCerosDeMas(n, pctDecimales);

String _sinCerosDeMas(double n, int decimales) {
  final t = n.toStringAsFixed(decimales);
  return (t.contains('.') ? t.replaceFirst(RegExp(r'\.?0+$'), '') : t).replaceFirst('.', ',');
}

/// Los céntimos de «total × % / 100» redondeados como el servidor (`round(…, 2)` de PHP; `centimos` de la web):
/// 1.000 × 12,2545 % es 122,545 y en coma flotante 122,54499…, que redondeado a secas bajaría a 122,54.
double centimos(double n) => double.parse((n * 100).toStringAsPrecision(12)).round() / 100;

/// «01/10/2026» de «2026-10-01» (el vencimiento) o de «01/10/2026» (la emisión, como la da CxC2), como `fecha` de la
/// web. Lo que no es ninguna de las dos, vacío.
String fechaDescuento(String t) {
  final s = t.length > 10 ? t.substring(0, 10) : t;
  if (RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(s)) return s;
  final p = s.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : '';
}

/// Una factura con saldo del cliente (`DescuentoDelChat::facturas`) y, la elegida, con su cabecera
/// (`DescuentoDelChat::factura`: lo del modal de CxC2).
class FacturaDescuento {
  FacturaDescuento({
    required this.numero,
    required this.fecha,
    required this.vence,
    required this.total,
    required this.saldo,
    required this.diasVencida,
    required this.yaReportado,
    required this.ambigua,
    required this.vencida,
    required this.valery,
    required this.conLineas,
    required this.descPendiente,
    this.pagado = 0,
    this.totalOriginal = 0,
    this.descuentoTotal = 0,
    this.negociacion = '',
    this.sugeridoPct,
  });

  factory FacturaDescuento.fromJson(Map<String, dynamic> j) {
    final sugerido = aNumONulo(j['sugerido_pct']);
    return FacturaDescuento(
      numero: aTexto(j['numero']),
      fecha: aTexto(j['fecha']),
      vence: aTexto(j['vence']),
      total: aNum(j['total']),
      saldo: aNum(j['saldo']),
      diasVencida: aInt(j['dias_vencida']),
      yaReportado: aNum(j['ya_reportado']),
      ambigua: aBool(j['ambigua']),
      vencida: aBool(j['vencida']),
      valery: aBool(j['valery']),
      conLineas: aBool(j['con_lineas']),
      descPendiente: aNum(j['desc_pendiente']),
      pagado: aNum(j['pagado']),
      totalOriginal: aNum(j['total_original']),
      descuentoTotal: aNum(j['descuento_total']),
      negociacion: aTexto(j['negociacion']).trim(),
      sugeridoPct: sugerido != null && sugerido > 0 ? sugerido : null,
    );
  }

  /// Tal cual lo manda el servidor (los ceros de delante cuentan).
  final String numero;
  final String fecha;
  final String vence;
  final double total;
  final double saldo;
  final int diasVencida;

  /// Lo que hay en cobros sin procesar.
  final double yaReportado;

  /// El mismo número dos veces en este cliente (tienda y GHM OIL): se pide desde CxC2.
  final bool ambigua;
  final bool vencida;

  /// De la cartera migrada de Valery (`origen_migracion = 'GHM_OIL'`).
  final bool valery;

  /// Sin productos (las de Valery llegaron sin ellos): solo admite el descuento general.
  final bool conLineas;

  /// Lo que ya hay pedido en descuentos sin procesar: se SUMARÍA al nuevo.
  final double descPendiente;

  // Solo la elegida:
  final double pagado;

  /// El total al precio de LISTA y lo que ya lleva de descuento (del POS o de CxC2).
  final double totalOriginal;
  final double descuentoTotal;

  /// «Contado · Divisa», la negociación que dejó el POS.
  final String negociacion;

  /// El descuento del día como SUGERENCIA (la regla de `pctNegociado()`, que aplica el servidor): null si no toca.
  final double? sugeridoPct;
}

/// Un producto de la factura elegida: `precio` es el de lista y `actual`, el de HOY (puede llevar ya un descuento
/// del POS). El servidor rebaja desde `actual` (`Cxc2Controller::descuentoDeFactura`).
class LineaDescuento {
  const LineaDescuento({required this.id, required this.producto, required this.cantidad, required this.precio, required this.subtotal, required this.actual});

  factory LineaDescuento.fromJson(Map<String, dynamic> j) => LineaDescuento(
        id: aInt(j['id']),
        producto: aTexto(j['producto']),
        cantidad: aNum(j['cantidad']),
        precio: aNum(j['precio']),
        subtotal: aNum(j['subtotal']),
        actual: aNum(j['actual']),
      );

  final int id;
  final String producto;
  final double cantidad;
  final double precio;
  final double subtotal;
  final double actual;
}

/// La rebaja de una línea, contada como el servidor (`rebajaDe` de la web): el % se toma del precio de lista, pero
/// se rebaja desde el precio de HOY. Lista $50, vendido a $45 y 20 % → precio $40: rebaja $5 por unidad, no $10.
double rebajaDe(LineaDescuento l, double pct) {
  if (!(pct > 0)) return 0;
  final v = r2((l.actual - r4(l.precio * (1 - pct / 100))) * l.cantidad);
  return v > 0 ? v : 0;
}

/// Lo que ya lleva de descuento esa línea sobre su precio de lista (`yaLleva`).
double yaLleva(LineaDescuento l) => l.precio > 0 ? r2((l.precio - l.actual) / l.precio * 100) : 0;

/// Un producto que va en la solicitud.
typedef LineaPedida = ({int lineId, double pct, String producto, double rebaja});

/// Lo que se va a pedir, y si se puede pedir (`calculo` de la web).
class CalculoDescuento {
  const CalculoDescuento({required this.monto, required this.pct, required this.err, required this.lineas});

  final double monto;

  /// El % de la factura (solo el general).
  final double pct;

  /// Vacío si se puede pedir.
  final String err;
  final List<LineaPedida> lineas;

  bool get ok => monto > 0 && err.isEmpty;
}

CalculoDescuento calcularDescuento({
  required FacturaDescuento f,
  required String tipo,
  required String monto,
  required List<LineaDescuento> lineas,
  required Map<int, String> pctLinea,
}) {
  if (tipo == 'general') {
    final m = leerMonto(monto);
    final pct = f.total > 0 ? r4(m / f.total * 100) : 0.0;
    var err = '';
    if (m > f.saldo + 0.005) {
      err = 'Supera el saldo de la factura (${usd(f.saldo)}).';
    } else if (pct > 100) {
      err = 'No puede pasar del 100 %.';
    }
    return CalculoDescuento(monto: m, pct: pct, err: err, lineas: const []);
  }
  var total = 0.0;
  var pasado = false;
  final usadas = <LineaPedida>[];
  for (final l in lineas) {
    final p = leerPct(pctLinea[l.id]);
    if (p > 100) pasado = true;
    if (!(p > 0)) continue;
    final rb = rebajaDe(l, p);
    total += rb;
    usadas.add((lineId: l.id, pct: p, producto: l.producto, rebaja: rb));
  }
  total = r2(total);
  var err = '';
  if (pasado) {
    err = 'Ningún producto puede pasar del 100 %.';
  } else if (total > f.saldo + 0.005) {
    err = 'Supera el saldo de la factura (${usd(f.saldo)}).';
  } else if (usadas.isNotEmpty && !(total > 0)) {
    err = 'Esos productos ya llevan ese descuento: no cambia nada.';
  }
  return CalculoDescuento(monto: total, pct: 0, err: err, lineas: usadas);
}

/// La solicitud en curso (el `S` de la web). Desde el 29 oct 2026 la pantalla la guarda como borrador en el teléfono
/// ([aBorrador], con el cliente, sus facturas y la elegida tal como las dio el servidor: así se sigue sin red); el
/// servidor la vuelve a validar entera al enviarla.
class DescuentoEstado extends ChangeNotifier {
  DescuentoEstado({required this.api, required this.local, this.conv = 0});

  final Api api;
  final AlmacenLocal local;

  /// La conversación desde la que se abrió: si es un grupo con la herramienta y la persona es miembro, la ficha queda
  /// ahí; si no, en su «Tú» (lo decide el servidor, `DescuentoDelChat::publicarFicha`).
  final int conv;

  static const _claveAbierta = 'ghm_dsc_factura_abierta';

  // ── Paso 1: el cliente ──
  String q = '';

  /// null mientras no se ha cargado nada.
  List<ClienteCobro>? clientes;
  String errClientes = '';
  bool cargandoClientes = false;
  int _gen = 0;

  // ── Paso 2: la factura ──
  ClienteCobro? cliente;
  List<FacturaDescuento>? facturas;
  String errFacturas = '';

  /// `todas`, `vencidas` o `valery`.
  String filtro = 'todas';

  // ── Paso 3: el descuento ──
  FacturaDescuento? factura;

  /// La factura entera (`CobroFormulario::contenidoDelHistorial`, con la nota interna): sus datos, lo que compró y sus
  /// movimientos.
  Map<String, dynamic>? contenido;
  List<LineaDescuento> lineas = const [];

  /// `general` o `producto`.
  String tipo = 'general';
  String pct = '';
  String monto = '';
  final pctLinea = <int, String>{};

  /// «La factura» sale abierta; si se pliega, este teléfono lo recuerda (`dsc_factura_abierta` de la web).
  bool facturaAbierta = true;

  // ── Paso 4: el motivo y enviar ──
  String motivo = '';
  bool enviando = false;
  String errEnvio = '';

  /// Lo que contestó el servidor al enviar (`id`, `monto`, `msg`, `ficha_en`).
  Map<String, dynamic>? hecho;

  /// Lo que se dice en el chat al cerrar si se envió alguna: como el aviso de la web (`descuento_chat`).
  String? avisoParaElChat;

  // Lo que mandó el servidor, tal cual: va en el borrador (29 oct 2026) para pintarlo otra vez sin red.
  List<Map<String, dynamic>>? _facturasJson;
  Map<String, dynamic>? _facturaJson;
  List<Map<String, dynamic>> _lineasJson = const [];

  static String _sinRed(ApiError e) => '${e.avisoCorto}. Revisa la señal e inténtalo otra vez.';

  /// Si «La factura» estaba plegada la última vez.
  Future<void> iniciar() async {
    facturaAbierta = await local.leer(_claveAbierta) != '0';
    _avisar();
  }

  Future<void> plegarFactura(bool abierta) async {
    facturaAbierta = abierta;
    _avisar();
    await local.guardar(_claveAbierta, abierta ? '1' : '0');
  }

  // ── Paso 1 ──

  /// Sin texto, los de siempre (los que deben primero); con texto, el buscador de CxC2 en su cartera.
  Future<void> cargarClientes() async {
    final mia = ++_gen;
    final t = q.trim();
    cargandoClientes = true;
    _avisar();
    try {
      final r = exigirExito(await api.get('/descuento/clientes', query: {'q': t}));
      if (mia != _gen) return;
      clientes = aListaDeMapas(r['clientes']).map(ClienteCobro.fromJson).toList();
      errClientes = '';
    } on ApiError catch (e) {
      if (mia != _gen) return;
      clientes = const [];
      errClientes = e.sinRed ? _sinRed(e) : (e.mensaje.isEmpty ? 'No se pudo cargar la lista.' : e.mensaje);
    }
    cargandoClientes = false;
    _avisar();
  }

  /// Elige el cliente y trae sus facturas. El paso 2 enseña el error si no se pudieron traer.
  Future<void> elegirCliente(ClienteCobro c) async {
    if (cliente?.id != c.id) {
      factura = null;
      filtro = 'todas';
    }
    cliente = c;
    facturas = null;
    _facturasJson = null;
    _avisar();
    await cargarFacturas();
  }

  /// También «Reintentar»: mientras llegan, el paso 2 dice «Cargando sus facturas…».
  Future<void> cargarFacturas() async {
    final c = cliente;
    if (c == null) return;
    facturas = null;
    _facturasJson = null;
    errFacturas = '';
    _avisar();
    try {
      final r = exigirExito(await api.get('/descuento/cliente/${c.id}'));
      _ponerFacturas(r);
    } on ApiError catch (e) {
      facturas = const [];
      errFacturas = e.sinRed ? _sinRed(e) : (e.mensaje.isEmpty ? 'No se pudieron cargar sus facturas.' : e.mensaje);
    }
    _avisar();
  }

  void _ponerFacturas(Map<String, dynamic> r) {
    _facturasJson = aListaDeMapas(r['facturas']);
    facturas = _facturasJson!.map(FacturaDescuento.fromJson).toList();
    errFacturas = '';
  }

  // ── Paso 2 ──

  static bool _pasa(String filtro, FacturaDescuento f) => switch (filtro) {
        'vencidas' => f.vencida,
        'valery' => f.valery,
        _ => true,
      };

  List<FacturaDescuento> get filtradas => (facturas ?? const <FacturaDescuento>[]).where((f) => _pasa(filtro, f)).toList();

  int cuantas(String clave) => (facturas ?? const <FacturaDescuento>[]).where((f) => _pasa(clave, f)).length;

  void elegirFiltro(String clave) {
    filtro = clave;
    _avisar();
  }

  /// Abre la factura con su cabecera y sus productos. Devuelve el error, o null.
  Future<String?> elegirFactura(String numero) async {
    final c = cliente;
    if (c == null) return 'Elige primero el cliente.';
    final Map<String, dynamic> r;
    try {
      r = exigirExito(await api.get('/descuento/cliente/${c.id}/factura', query: {'numero': numero}));
    } on ApiError catch (e) {
      return e.sinRed ? _sinRed(e) : (e.mensaje.isEmpty ? 'No se pudo abrir la factura.' : e.mensaje);
    }
    final otra = factura == null || factura!.numero != aTexto(aMapa(r['factura'])['numero']);
    final f = _ponerFactura(r);
    if (otra) {
      tipo = 'general';
      pct = '';
      monto = '';
      pctLinea.clear();
      motivo = '';
      errEnvio = '';
      // El descuento del día se propone, como en CxC2; lo que se teclee después ya no se pisa.
      final s = f.sugeridoPct;
      if (s != null) ponerPct(s);
    }
    _avisar();
    return null;
  }

  /// La factura de `descuento/cliente/{id}/factura`: su cabecera, la factura entera y sus productos.
  FacturaDescuento _ponerFactura(Map<String, dynamic> r) {
    _facturaJson = aMapa(r['factura']);
    final f = FacturaDescuento.fromJson(_facturaJson!);
    factura = f;
    contenido = r['contenido'] is Map<String, dynamic> ? r['contenido'] as Map<String, dynamic> : null;
    _lineasJson = aListaDeMapas(r['lineas']);
    lineas = _lineasJson.map(LineaDescuento.fromJson).toList();
    return f;
  }

  // ── Paso 3 ──

  /// El % y su monto sobre el TOTAL de la factura (`ponerPct`).
  void ponerPct(double p) {
    final f = factura;
    pct = p > 0 ? pctCampo(p) : '';
    monto = p > 0 && f != null ? formatoMonto(centimos(f.total * p / 100)) : '';
    _avisar();
  }

  /// El % y los $ se escriben en los dos sentidos; lo que se aplica es el monto, como en CxC2. El % con hasta 5
  /// decimales, cortados ([leerPctGeneral]).
  void escribirPct(String t) {
    final f = factura;
    pct = t;
    final p = leerPctGeneral(t);
    monto = p > 0 && f != null ? formatoMonto(centimos(f.total * p / 100)) : '';
    _avisar();
  }

  /// El % que sale de los $, con hasta 4 decimales (como la web).
  void escribirMonto(String t) {
    final f = factura;
    monto = t;
    final m = leerMonto(t);
    pct = m > 0 && f != null && f.total > 0 ? pctCampo(r4(m / f.total * 100)) : '';
    _avisar();
  }

  /// Como en CxC2: al pasar a «por producto», el descuento del día va en las líneas que estén en 0.
  void elegirTipo(String t) {
    final f = factura;
    if (f == null || tipo == t || (t == 'producto' && !f.conLineas)) return;
    tipo = t;
    final s = f.sugeridoPct;
    if (t == 'producto' && s != null) {
      for (final l in lineas) {
        if (!(leerPct(pctLinea[l.id]) > 0)) pctLinea[l.id] = cantidad(s);
      }
    }
    _avisar();
  }

  /// «Mismo % a todos».
  void aplicarATodas(String t) {
    final p = leerPct(t);
    for (final l in lineas) {
      pctLinea[l.id] = p > 0 ? cantidad(p) : '';
    }
    _avisar();
  }

  void escribirPctLinea(int id, String t) {
    pctLinea[id] = t;
    _avisar();
  }

  CalculoDescuento get calculo {
    final f = factura;
    if (f == null) return const CalculoDescuento(monto: 0, pct: 0, err: '', lineas: []);
    return calcularDescuento(f: f, tipo: tipo, monto: monto, lineas: lineas, pctLinea: pctLinea);
  }

  /// El saldo con que quedaría la factura al procesarlo.
  double get saldoAlProcesar {
    final f = factura;
    if (f == null) return 0;
    final s = r2(f.saldo - calculo.monto);
    return s > 0 ? s : 0;
  }

  // ── Paso 4 ──

  /// Las letras del motivo (`Array.from(...).length` de la web: un emoji cuenta como una).
  int get largoMotivo => motivo.trim().runes.length;
  int get faltanLetras => motivoMinDescuento - largoMotivo;

  void escribirMotivo(String t) {
    motivo = t;
    _avisar();
  }

  bool get puedeEnviar => !enviando && calculo.ok && faltanLetras <= 0;

  /// Los campos del «Registrar Descuento», como el `cuerpo` de la web: números con punto, el detalle en una lista.
  Map<String, dynamic> cuerpo() {
    final k = calculo;
    return {
      'contact_id': cliente?.id ?? 0,
      'invoice_no': factura?.numero ?? '',
      'tipo': tipo,
      'observacion': motivo.trim(),
      'conversacion_id': conv,
      if (tipo == 'general') ...{'pct': k.pct, 'monto': k.monto},
      if (tipo != 'general') 'detalle': [for (final l in k.lineas) {'line_id': l.lineId, 'pct': l.pct}],
    };
  }

  /// `POST descuento`. Devuelve si salió.
  Future<bool> enviar() async {
    if (!puedeEnviar) return false;
    enviando = true;
    errEnvio = '';
    _avisar();
    try {
      final r = exigirExito(await api.postJson('/descuento', cuerpo()));
      hecho = r;
      avisoParaElChat = '🏷️ Solicitud de descuento #${aInt(r['id'])} enviada';
      enviando = false;
      _avisar();
      return true;
    } on ApiError catch (e) {
      errEnvio = e.sinRed ? _sinRed(e) : (e.mensaje.isEmpty ? 'No se pudo enviar la solicitud.' : e.mensaje);
      enviando = false;
      _avisar();
      return false;
    }
  }

  /// «Pedir otro»: todo de cero, también la lista de clientes.
  void otro() {
    cliente = null;
    factura = null;
    facturas = null;
    contenido = null;
    lineas = const [];
    hecho = null;
    motivo = '';
    errEnvio = '';
    q = '';
    clientes = null;
    _facturasJson = null;
    _facturaJson = null;
    _lineasJson = const [];
    _avisar();
  }

  // ── El borrador (29 oct 2026) ──

  /// Con el cliente elegido ya hay algo que no se debe perder (como el cobro); enviada, ya no.
  bool get valeLaPena => cliente != null && hecho == null;

  /// La solicitud a medias, con lo que dio el servidor tal cual (el cliente, sus facturas, la elegida con lo que
  /// compró): así se vuelve a pintar sin red.
  Map<String, dynamic> aBorrador() => {
        'vale': valeLaPena,
        'cliente': cliente?.toJson(),
        'filtro': filtro,
        'facturas': _facturasJson,
        if (factura != null && _facturaJson != null) ...{
          'factura': _facturaJson,
          'contenido': contenido,
          'lineas': _lineasJson,
          'tipo': tipo,
          'pct': pct,
          'monto': monto,
          'pct_linea': {for (final e in pctLinea.entries) '${e.key}': e.value},
          'motivo': motivo,
        },
      };

  /// «Seguir» con la solicitud a medias: todo como se guardó, sin pedir nada; [completarDelServidor] la pone al día.
  void restaurarBorrador(Map<String, dynamic> b) {
    final c = aMapa(b['cliente']);
    if (c.isEmpty) return;
    cliente = ClienteCobro.fromJson(c);
    filtro = const ['todas', 'vencidas', 'valery'].contains(aTexto(b['filtro'])) ? aTexto(b['filtro']) : 'todas';
    _facturasJson = b['facturas'] is List ? aListaDeMapas(b['facturas']) : null;
    facturas = _facturasJson?.map(FacturaDescuento.fromJson).toList();
    errFacturas = '';
    final f = aMapa(b['factura']);
    if (f.isNotEmpty) {
      _ponerFactura(b);
      tipo = aTexto(b['tipo']) == 'producto' && factura!.conLineas ? 'producto' : 'general';
      pct = aTexto(b['pct']);
      monto = aTexto(b['monto']);
      pctLinea
        ..clear()
        ..addAll({for (final e in aMapa(b['pct_linea']).entries) aInt(e.key): aTexto(e.value)});
      motivo = aTexto(b['motivo']);
    }
    _avisar();
  }

  /// Tras seguir un borrador: las facturas del cliente y la elegida, otra vez del servidor (el saldo pudo cambiar). Sin
  /// red se queda lo guardado, y el servidor lo valida todo al enviar. Lo que se haya tecleado no se toca.
  Future<void> completarDelServidor() async {
    final c = cliente;
    if (c == null) return;
    if (facturas == null) {
      await cargarFacturas();
    } else {
      try {
        final r = exigirExito(await api.get('/descuento/cliente/${c.id}'));
        if (cliente?.id != c.id) return;
        _ponerFacturas(r);
      } on ApiError {
        // Sin red: las guardadas.
      }
    }
    final f = factura;
    if (f == null || cliente?.id != c.id) {
      _avisar();
      return;
    }
    try {
      final r = exigirExito(await api.get('/descuento/cliente/${c.id}/factura', query: {'numero': f.numero}));
      // Mientras llegaba se eligió otra: esa manda.
      if (cliente?.id == c.id && factura?.numero == f.numero) _ponerFactura(r);
    } on ApiError {
      // Sin red: la guardada.
    }
    _avisar();
  }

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
