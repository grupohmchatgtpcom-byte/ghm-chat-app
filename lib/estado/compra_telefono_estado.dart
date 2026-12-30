import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';

// «Verificar y cargar como compra» NATIVO (app 0.9.7, 28 oct 2026), el flujo para el teléfono que la web estrenó ese día
// (`chat/partials/inventario_compra.blade.php`, Marcos: «lo que hiciste para verificar es traer la versión web, que no
// está adaptada para el teléfono»). Cuatro pasos —factura, productos, gastos y revisar— contra las MISMAS rutas de la web
// con el token (`mi-panel/inventario/carga/{id}/compra*`, `App\Compras\CompraEnTelefono`).
//
// NO es otra compra: guarda con el `store()` de «Agregar compra» y los campos de su formulario, y LA CUENTA LA HACE EL
// SERVIDOR (`LineaCompra`, por `…/compra/calcular`). Aquí no se calcula ningún costo: se pide y se enseña. Lo único que se
// copia de la web es lo que la web hace en JavaScript sin preguntar: leer lo tecleado (`numCompra`), cambiar de empaque
// conservando el precio por unidad (`cambiarEmpaqueDe`, de `compra_lineas.js`) y lo que se valida antes de pasar de paso
// (`erroresDe`, lo mismo que vuelve a mirar el servidor al guardar).
//
// Lo que se escribe viaja como el `CP.d` de la web (las mismas claves y las líneas tal como las dio el servidor, más lo
// editado), con los números como NÚMEROS: el servidor los formatea con la moneda del negocio para `store()`.

/// Lo que se teclea en un recuadro de la compra (`num` de la web): con coma o punto decimal; con los dos, el último es el
/// decimal («1.234,50» o «1,234.50»). NO es `leerMonto`: ese lee «1.500» como mil quinientos y redondea a céntimos, y
/// aquí «0,946» litros o un precio por unidad de 4 decimales valen lo que dicen.
double numCompra(String? v) {
  var s = (v ?? '').replaceAll(RegExp(r'\s'), '');
  if (s.contains(',') && s.contains('.')) {
    s = s.lastIndexOf(',') > s.lastIndexOf('.') ? s.replaceAll('.', '').replaceFirst(',', '.') : s.replaceAll(',', '');
  } else {
    s = s.replaceFirst(',', '.');
  }
  // Como `parseFloat`: lo que haya de número al principio.
  final m = RegExp(r'^-?(\d+(\.\d+)?|\.\d+)').firstMatch(s);
  final n = m == null ? null : double.tryParse(m.group(0)!);
  return n != null && n.isFinite ? n : 0;
}

/// Un número dentro de un recuadro (`enCaja` de la web): sin miles, con coma decimal y sin ceros de más; vacío si es 0.
String enCaja(num? n) {
  final v = (n ?? 0).toDouble();
  if (v == 0 || !v.isFinite) return '';
  final t = ((v * 10000).round() / 10000).toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return t.replaceFirst('.', ',');
}

/// «$1.234,56».
String usdCompra(num n) => '\$${formatoMonto(n)}';

/// «3», «2,5» o «1.000»: una cantidad sin ceros de más (`cant` de la web).
String cantCompra(num n) => formatoMonto((n * 10000).round() / 10000).replaceFirst(RegExp(r',?0+$'), '');

/// Cómo se nombra cada empaque: uno, varios y «el bulto» (`EMP` de la web). 14 nov 2026, todo es bulto: la clave `caja` (el
/// bulto de la ficha) se escribe «bulto»; el bulto viejo (`bulto`) ya no se ofrece, pero una línea guardada así se sigue
/// leyendo.
const empaquesTexto = {
  'caja': ('bulto', 'bultos', 'el bulto'),
  'bulto': ('bulto', 'bultos', 'el bulto'),
  'unidad': ('unidad', 'unidades', 'la unidad'),
};

/// Los empaques que se ofrecen al elegir cómo llegó: los que manda el servidor (`empaques` de `LineaCompra::EMPAQUES`, desde
/// el 14 nov 2026 «Bulto» y «Unidad»), y el bulto viejo solo si la línea ya lo trae. Un servidor de antes no los manda: los
/// tres de siempre.
Map<String, String> empaquesAOfrecer(Map<String, dynamic>? delServidor, String deLaLinea) {
  final ofrecidos = <String, String>{
    for (final e in (delServidor ?? const {}).entries)
      if (aTexto(e.value).trim().isNotEmpty) e.key: aTexto(e.value).trim(),
  };
  if (ofrecidos.isEmpty) return const {'caja': 'Caja', 'bulto': 'Bulto', 'unidad': 'Unidad'};
  if (deLaLinea == 'bulto' && !ofrecidos.containsKey('bulto')) {
    // Antes de la unidad, como la web.
    final sinUnidad = Map.of(ofrecidos)..remove('unidad');
    return {...sinUnidad, 'bulto': 'Bulto', if (ofrecidos.containsKey('unidad')) 'unidad': ofrecidos['unidad']!};
  }
  return ofrecidos;
}

/// «Stock en la tienda: …» de la hoja de un producto, como la web: como se maneja la tienda (`stock_texto`, 14 nov 2026:
/// «266 bultos 1x6 y 4 sueltas» donde cuenta por bulto, «5 Pc(s)» en una tienda), o el número y su unidad de un servidor de
/// antes. Vacío si no se sabe.
String stockEnTienda(Map<String, dynamic> l) {
  final texto = aTexto(l['stock_texto']).trim();
  if (texto.isNotEmpty) return 'Stock en la tienda: $texto';
  if (l['stock'] == null) return '';
  final unidad = aTexto(l['unidad']);
  return 'Stock en la tienda: ${cantCompra(aNum(l['stock']))}${unidad.isEmpty ? '' : ' $unidad'}';
}

/// Lo que dice la tarjeta de un producto: cuántos llegaron, el precio y el descuento («3 bultos × 6 u · $60,00 el bulto ·
/// −10 %»), como `detalleLinea` de la web.
String detalleLinea(Map<String, dynamic> l) {
  final empaque = aTexto(l['empaque']);
  final e = empaquesTexto[empaque] ?? empaquesTexto['unidad']!;
  final cajas = aNum(l['cajas']);
  final q = empaque == 'unidad' ? '${cantCompra(cajas)} u' : '${cantCompra(cajas)} ${cajas == 1 ? e.$1 : e.$2} × ${cantCompra(aNum(l['uds']))} u';
  final precio = aNum(l['precio']);
  final p = precio > 0 ? '${usdCompra(precio)}${empaque == 'unidad' ? ' c/u' : ' ${e.$3}'}' : 'sin precio';
  final desc = aNum(l['desc_valor']);
  final dsc = desc > 0 ? ' · −${aTexto(l['desc_tipo']) == 'monto' ? usdCompra(desc) : '${cantCompra(desc)} %'}' : '';
  return '$q · $p$dsc';
}

/// Cambiar de empaque conserva el precio POR UNIDAD, como «Agregar compra» (`cambiarEmpaque` de `compra_lineas.js`, que
/// copia la web): de 3 cajas de 6 a $60 la caja, en unidades son 18 a $10; y de vuelta a caja, 3 a $60. Sin saber cuánto
/// trae el empaque nuevo, el precio queda por unidad y la línea `pendiente` hasta que se escriba ([ponerUdsDe]).
void cambiarEmpaqueDe(Map<String, dynamic> l, String tipo) {
  final usaba = aNum(l['uds']) > 0 ? aNum(l['uds']) : 1.0;
  final antesUds = aTexto(l['empaque']) == 'unidad' ? 1.0 : math.max(1.0, usaba);
  final unidades = aNum(l['cajas']) * antesUds;
  final propuesta = tipo == 'unidad' ? 1.0 : aNum(aMapa(l['sugeridas'])[tipo]);
  final uds = tipo == 'unidad' ? 1.0 : (propuesta > 1 ? propuesta : (aTexto(l['empaque']) != 'unidad' && antesUds > 1 ? antesUds : 0.0));
  void escalar(double k) {
    l['precio'] = aNum(l['precio']) * k;
    l['gasto_fijo'] = aNum(l['gasto_fijo']) * k;
    if (aTexto(l['desc_tipo']) == 'monto') l['desc_valor'] = aNum(l['desc_valor']) * k;
  }

  l['empaque'] = tipo;
  if (tipo == 'unidad' || uds == 0) {
    escalar(1 / antesUds);
    l['uds'] = tipo == 'unidad' ? 1.0 : 0.0;
    l['cajas'] = unidades;
    l['pendiente'] = tipo != 'unidad';
    return;
  }
  escalar(uds / antesUds);
  l['uds'] = uds;
  l['cajas'] = math.max(1.0, (unidades / uds + 1e-9).floorToDouble());
  l['pendiente'] = false;
}

/// Lo que trae el empaque, escrito en la hoja del producto. Si la línea venía por unidad (`pendiente`), escribirlo la
/// primera vez pasa el precio a ser por empaque y las unidades a empaques, como la web. Dice si cambió algo más que las
/// unidades (entonces los demás recuadros se repintan).
bool ponerUdsDe(Map<String, dynamic> l, double uds) {
  if (l['pendiente'] == true && uds > 1) {
    l['precio'] = aNum(l['precio']) * uds;
    l['gasto_fijo'] = aNum(l['gasto_fijo']) * uds;
    if (aTexto(l['desc_tipo']) == 'monto') l['desc_valor'] = aNum(l['desc_valor']) * uds;
    l['cajas'] = math.max(1.0, (aNum(l['cajas']) / uds + 1e-9).floorToDouble());
    l['pendiente'] = false;
    l['uds'] = uds;
    return true;
  }
  l['uds'] = uds;
  return false;
}

/// El tipo de un archivo por su extensión, para la parte del formulario (el servidor mira la extensión del nombre).
String? tipoDeArchivo(String ext) => switch (ext.toLowerCase()) {
      'pdf' => 'application/pdf',
      'jpg' || 'jpeg' || 'jfif' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      'avif' => 'image/avif',
      'csv' => 'text/csv',
      'zip' => 'application/zip',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => null,
    };

/// Un archivo elegido para la compra: el del teléfono y el nombre con que sube (acortado si pasa de lo que cabe).
class ArchivoCompra {
  const ArchivoCompra(this.archivo, this.nombre);

  final File archivo;
  final String nombre;

  String get ext => nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';

  bool get esImagen => const ['jpg', 'jpeg', 'jfif', 'png', 'webp', 'gif'].contains(ext);
}

/// La compra que se está cargando (el `CP` de la web): el borrador del servidor ([b]), lo que se escribe ([d]), la cuenta
/// ([calc]), los archivos, el paso y los errores por campo (las mismas claves del servidor: `proveedor`, `tasa`, `fecha`,
/// `adjuntos`, `lineas`, `linea_N`, `pronto`, `bloqueo`, y `general`).
class CompraTelefonoEstado extends ChangeNotifier {
  CompraTelefonoEstado({
    required this.api,
    required this.local,
    required this.id,
    this.miId = 0,
    this.espera = const Duration(milliseconds: 220),
    this.esperaLocal = const Duration(milliseconds: 400),
  });

  final Api api;
  final AlmacenLocal local;

  /// La solicitud de carga.
  final int id;

  /// Quién mira: el borrador del teléfono es suyo (con «Cambiar de cuenta», el mismo teléfono tiene varias).
  final int miId;

  /// Cuánto se espera, mientras se escribe, antes de pedir la cuenta (la de la web) y antes de guardar en el teléfono.
  final Duration espera;
  final Duration esperaLocal;

  bool cargando = true;
  String? error;
  bool errorSinRed = false;

  /// Lo que este flujo no sabe llevar (lotes, vencimientos, otra moneda…: `CompraEnTelefono::noSoportado`): entonces la
  /// compra se carga en la pantalla web, como antes.
  String? noSoportado;

  Map<String, dynamic>? b;
  Map<String, dynamic> d = {};
  Map<String, dynamic>? calc;

  /// Se pidió la cuenta y todavía no llegó: el total de abajo se ve apagado.
  bool esperando = false;
  int paso = 1;
  Map<String, String> errores = {};

  /// Ya se tocó algo: salir pregunta, y lo escrito se guarda en el teléfono.
  bool sucio = false;

  /// La compra a medio cargar que quedó en el teléfono, si la hay (se ofrece seguir con ella en el paso 1).
  ({DateTime cuando, Map<String, dynamic> d})? guardado;

  final docs = <ArchivoCompra>[];
  final fotos = <ArchivoCompra>[];

  bool guardando = false;
  double progreso = 0;

  /// Lo que contestó el servidor al guardar: `msg`, `compra` (su referencia) y `detalle` (la hoja de la carga).
  Map<String, dynamic>? guardada;

  int _seq = 0;
  Timer? _tCalc;
  Timer? _tLocal;
  bool _cerrado = false;

  String get base => '/mi-panel/inventario/carga/$id/compra';

  Map<String, dynamic> get solicitud => aMapa(b?['solicitud']);
  String get version => aTexto(solicitud['version']);
  String get _clave => 'ghm_compra_tel_${miId}_${id}_${version.replaceAll(RegExp(r'\D'), '')}';

  Map<String, String> _etiquetas(String k) => {for (final e in aMapa(b?[k]).entries) e.key: aTexto(e.value)};
  Map<String, String> get tasas => _etiquetas('tasas');
  Map<String, String> get repartos => _etiquetas('repartos');
  Map<String, String> get empaques => _etiquetas('empaques');

  Map<String, dynamic> get limites => aMapa(b?['limites']);
  int get maxArchivos => aInt(limites['max']) > 0 ? aInt(limites['max']) : 4;
  int get maxBytes => aInt(limites['bytes']) > 0 ? aInt(limites['bytes']) : 10000000;
  int get maxNombre => aInt(limites['max_nombre']) > 0 ? aInt(limites['max_nombre']) : 150;
  List<String> _lista(dynamic v) => v is List ? v.map((x) => aTexto(x).toLowerCase()).where((x) => x.isNotEmpty).toList() : const [];
  List<String> get extDocumento => _lista(limites['ext_documento']);
  List<String> get extFoto => _lista(limites['ext_foto']);

  List<Map<String, dynamic>> get adjuntosTienda => aListaDeMapas(b?['adjuntos_tienda']);
  List<String> get omitidas => b?['omitidas'] is List ? (b!['omitidas'] as List).map(aTexto).where((x) => x.isNotEmpty).toList() : const [];
  String get refSugerida => aTexto(b?['ref_sugerida']);

  /// Las líneas, el gasto y el pronto pago de lo escrito: los mismos objetos que viajan al servidor (se editan ahí).
  List<Map<String, dynamic>> get lineas {
    final l = d['lineas'];
    if (l is List<Map<String, dynamic>>) return l;
    return d['lineas'] = aListaDeMapas(l);
  }

  Map<String, dynamic> _grupo(String k, Map<String, dynamic> vacio) {
    final g = d[k];
    if (g is Map<String, dynamic>) return g;
    return d[k] = vacio;
  }

  Map<String, dynamic> get gasto => _grupo('gasto', {'monto': 0, 'reparto': 'valor'});
  Map<String, dynamic> get pronto => _grupo('pronto', {'tipo': 'pct', 'valor': 0});
  Map<String, dynamic>? get proveedor => d['proveedor'] is Map<String, dynamic> ? d['proveedor'] as Map<String, dynamic> : null;
  Map<String, dynamic>? get proveedorDeLaSolicitud => b?['proveedor'] is Map<String, dynamic> ? b!['proveedor'] as Map<String, dynamic> : null;
  Map<String, dynamic> get totales => aMapa(calc?['totales']);

  /// La cuenta de la línea [i]. Solo si la cuenta es de estas mismas líneas: tras quitar una, mientras llega la nueva,
  /// los números serían de otra.
  Map<String, dynamic>? calcLinea(int i) {
    final l = aListaDeMapas(calc?['lineas']);
    return l.length == lineas.length && i >= 0 && i < l.length ? l[i] : null;
  }

  int get sinPrecio => lineas.where((l) => !(aNum(l['precio']) > 0)).length;

  // ── Abrir ──

  /// Lo escrito al empezar, desde el borrador del servidor (`nuevo` de la web).
  static Map<String, dynamic> nuevo(Map<String, dynamic> b) {
    final p = b['proveedor'] is Map<String, dynamic> ? Map<String, dynamic>.from(b['proveedor'] as Map<String, dynamic>) : null;
    return {
      'contact_id': p == null ? null : aInt(p['id']),
      'proveedor': p,
      'ref_no': '',
      'correlativo': aTexto(b['correlativo']),
      'fecha': aTexto(b['fecha']),
      'plazo': p != null && p['plazo'] != null ? aInt(p['plazo']) : '',
      'tasa': '',
      'notas': aTexto(b['notas']),
      'gasto': <String, dynamic>{'monto': 0, 'reparto': 'valor'},
      'pronto': <String, dynamic>{'tipo': 'pct', 'valor': 0},
      'lineas': <Map<String, dynamic>>[for (final l in aListaDeMapas(b['lineas'])) Map<String, dynamic>.from(l)],
      'version': aTexto(aMapa(b['solicitud'])['version']),
    };
  }

  /// Pide el borrador. Si la compra lleva lo que este flujo no sabe, queda [noSoportado]; si no se puede abrir (ya la
  /// verificaron, sin permiso), [error]. Mira si hay una a medio cargar en el teléfono.
  Future<void> abrir() async {
    cargando = true;
    error = null;
    errorSinRed = false;
    _avisar();
    try {
      final r = exigirExito(await api.get(base));
      final ns = aTexto(r['no_soportado']).trim();
      if (ns.isNotEmpty) {
        noSoportado = ns;
        cargando = false;
        _avisar();
        return;
      }
      b = r;
      d = nuevo(r);
      guardado = await _leerGuardado();
      cargando = false;
      _avisar();
      calcular();
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      errorSinRed = e.sinRed;
      cargando = false;
      _avisar();
    }
  }

  Future<({DateTime cuando, Map<String, dynamic> d})?> _leerGuardado() async {
    final g = await local.leer(_clave);
    if (g == null || g.isEmpty) return null;
    try {
      final j = jsonDecode(g);
      if (j is Map<String, dynamic> && j['d'] is Map<String, dynamic> && (j['d'] as Map<String, dynamic>)['lineas'] is List) {
        return (cuando: DateTime.tryParse(aTexto(j['t'])) ?? DateTime.now(), d: j['d'] as Map<String, dynamic>);
      }
    } on FormatException {
      // Roto: como si no hubiera nada.
    }
    return null;
  }

  /// «Seguir con ella»: lo guardado encima de lo nuevo (los archivos no se guardan: se vuelven a elegir).
  void seguirGuardado() {
    final g = guardado;
    final borrador = b;
    if (g == null || borrador == null) return;
    d = {...nuevo(borrador), ...g.d};
    d['lineas'] = aListaDeMapas(d['lineas']);
    if (d['proveedor'] is! Map<String, dynamic>) d['proveedor'] = null;
    guardado = null;
    sucio = true;
    errores = {};
    _avisar();
    calcular();
  }

  /// «Empezar de nuevo»: se olvida lo guardado.
  void empezarDeNuevo() {
    guardado = null;
    _olvidarLocal();
    _avisar();
  }

  // ── Escribir ──

  /// Algo cambió: se guarda en el teléfono y, si afecta a la cuenta, se pide otra vez.
  void tocado({bool cuenta = true}) {
    sucio = true;
    _tLocal?.cancel();
    _tLocal = Timer(esperaLocal, () => unawaited(_escribirLocal()));
    if (cuenta) {
      calcular();
    } else {
      _avisar();
    }
  }

  Future<void> _escribirLocal() => local.guardar(_clave, jsonEncode({'t': DateTime.now().toIso8601String(), 'd': d}));

  void _olvidarLocal() {
    _tLocal?.cancel();
    unawaited(local.guardar(_clave, ''));
  }

  /// Un campo de la cabecera (`correlativo`, `ref_no`, `notas`, `fecha`, `plazo`, `tasa`): no cambia la cuenta.
  void poner(String clave, dynamic valor) {
    d[clave] = valor;
    errores.remove(clave);
    tocado(cuenta: false);
  }

  /// El gasto adicional o el pronto pago (`gasto.monto`, `gasto.reparto`, `pronto.tipo`, `pronto.valor`): sí la cambian.
  void ponerEn(String grupo, String clave, dynamic valor) {
    (grupo == 'pronto' ? pronto : gasto)[clave] = valor;
    if (grupo == 'pronto') errores.remove('pronto');
    tocado();
  }

  void elegirProveedor(Map<String, dynamic> x) {
    d['contact_id'] = aInt(x['id']);
    d['proveedor'] = x;
    if (x['plazo'] != null) d['plazo'] = aInt(x['plazo']);
    errores.remove('proveedor');
    tocado();
  }

  /// Se editó la línea [i] en su hoja (la hoja escribe en `lineas[i]`).
  void lineaCambiada(int i) {
    errores.remove('linea_$i');
    tocado();
  }

  void quitarLinea(int i) {
    if (i < 0 || i >= lineas.length) return;
    lineas.removeAt(i);
    // Los errores van por posición: con una menos ya no señalan la que era.
    errores = {};
    tocado();
  }

  bool yaEsta(Map<String, dynamic> x) => lineas.any((l) => aInt(l['variation_id']) == aInt(x['variation_id']));

  /// Los proveedores o los productos que casan con [q] (al menos 2 letras, como el servidor).
  Future<List<Map<String, dynamic>>> buscar(String tipo, String q) async {
    final clave = tipo == 'proveedor' ? 'proveedores' : 'productos';
    final r = exigirExito(await api.get('$base/$clave', query: {'q': q.trim()}));
    return aListaDeMapas(r[clave]);
  }

  /// Agrega un producto con lo que propone «Agregar compra» (su caja, el precio de la última compra a este proveedor…).
  /// Devuelve su posición, para abrir su hoja.
  Future<int> agregarProducto(Map<String, dynamic> x) async {
    final r = exigirExito(await api.get('$base/producto', query: {
      'variation_id': '${aInt(x['variation_id'])}',
      'proveedor': d['contact_id'] == null ? '' : '${d['contact_id']}',
    }));
    final l = aMapa(r['linea']);
    if (l.isEmpty) throw ApiError(0, 'No llegó el producto: vuelve a intentarlo.');
    lineas.add(Map<String, dynamic>.from(l));
    errores.remove('lineas');
    tocado();
    return lineas.length - 1;
  }

  // ── Los archivos ──

  /// Agrega lo elegido a la factura (`docs`) o a las fotos, con las reglas del servidor (`limites`): cuántos, la
  /// extensión, el nombre y lo que pesa (`Media::uploadFile` descarta EN SILENCIO lo que pasa del límite: aquí se dice).
  /// Devuelve el aviso de lo que no entró, o null.
  String? agregarArchivos(String cual, List<File> nuevos) {
    final lista = cual == 'docs' ? docs : fotos;
    final ext = cual == 'docs' ? extDocumento : extFoto;
    String? aviso;
    var tomados = nuevos;
    final sitio = math.max(0, maxArchivos - lista.length);
    if (nuevos.length > sitio) {
      aviso = 'Como máximo $maxArchivos ${cual == 'docs' ? 'documentos' : 'fotos'}: se tomaron los primeros.';
      tomados = nuevos.take(sitio).toList();
    }
    for (final f in tomados) {
      final segmentos = f.uri.pathSegments.where((s) => s.isNotEmpty);
      var nombre = segmentos.isEmpty ? 'archivo' : Uri.decodeComponent(segmentos.last);
      final e = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
      if (!ext.contains(e)) {
        aviso = '«$nombre» no se puede adjuntar aquí (${ext.join(', ')}).';
        continue;
      }
      // Un nombre que no cabe en `media.file_name` se acorta, con su extensión (la web, a 60).
      if (nombre.length > maxNombre) nombre = '${nombre.substring(0, math.max(1, math.min(nombre.length, math.min(60, maxNombre - e.length - 1))))}.$e';
      final pesa = f.existsSync() ? f.lengthSync() : 0;
      if (pesa <= 0) {
        aviso = 'No se pudo leer «$nombre»: vuelve a elegirlo.';
        continue;
      }
      if (pesa > maxBytes) {
        aviso = '«$nombre» pasa de ${(maxBytes / 1000000).round()} MB.';
        continue;
      }
      lista.add(ArchivoCompra(f, nombre));
    }
    errores.remove('adjuntos');
    _avisar();
    return aviso;
  }

  void quitarArchivo(String cual, int i) {
    final lista = cual == 'docs' ? docs : fotos;
    if (i >= 0 && i < lista.length) lista.removeAt(i);
    _avisar();
  }

  // ── La cuenta: la del servidor ──

  /// Pide la cuenta con espera (mientras se escribe); una respuesta vieja no pisa a una nueva.
  void calcular() {
    if (b == null) return;
    _tCalc?.cancel();
    esperando = true;
    _avisar();
    _tCalc = Timer(espera, () => unawaited(_pedirCuenta()));
  }

  Future<void> _pedirCuenta() async {
    final mia = ++_seq;
    try {
      final c = exigirExito(await api.postJson('$base/calcular', d));
      if (_cerrado || mia != _seq) return;
      calc = c;
      esperando = false;
      _avisar();
    } on ApiError {
      if (_cerrado || mia != _seq) return;
      esperando = false;
      _avisar();
    }
  }

  // ── Los pasos ──

  void irA(int p) {
    paso = p.clamp(1, 4);
    _avisar();
  }

  /// Volver a un paso desde la barra de pasos o «Editar»: sin los errores de antes, como la web.
  void volverA(int p) {
    errores = {};
    irA(p);
  }

  /// Lo que impide pasar del paso [p] (`erroresDe` de la web): lo mismo que mira el servidor al guardar.
  Map<String, String> erroresDe(int p) {
    final e = <String, String>{};
    if (p == 1) {
      if (aInt(d['contact_id']) <= 0) e['proveedor'] = 'Elige el proveedor.';
      if (aTexto(d['fecha']).isEmpty) e['fecha'] = 'Pon la fecha de la compra.';
      if (aTexto(d['tasa']).isEmpty) e['tasa'] = 'Elige BCV, Euro o USDT.';
    }
    if (p == 2) {
      if (lineas.isEmpty) e['lineas'] = 'La compra no tiene productos: agrega al menos uno.';
      for (var i = 0; i < lineas.length; i++) {
        final l = lineas[i];
        final empaque = aTexto(l['empaque']);
        final desc = aNum(l['desc_valor']);
        if (!(aNum(l['cajas']) > 0)) {
          e['linea_$i'] = 'Falta cuántos llegaron.';
        } else if (empaque != 'unidad' && !(aNum(l['uds']) > 1)) {
          e['linea_$i'] = '¿Cuántas unidades trae ${(empaquesTexto[empaque] ?? empaquesTexto['caja']!).$3}?';
        } else if (aTexto(l['desc_tipo']) == 'monto' ? desc > aNum(l['precio']) + 0.00001 : desc > 100) {
          e['linea_$i'] = 'El descuento pasa del precio.';
        }
      }
    }
    if (p == 3 && aBool(calc?['pronto_malo'])) e['pronto'] = 'No puede pasar de lo que se le paga al proveedor.';
    return e;
  }

  /// El botón de abajo: valida el paso. Devuelve el primer error, o null si se puede seguir.
  String? validarPaso() {
    final e = erroresDe(paso);
    errores = e;
    _avisar();
    return e.isEmpty ? null : e.values.first;
  }

  // ── Guardar ──

  /// Guarda la compra: `datos` (lo escrito, en JSON) y los archivos en `documentos[]` y `fotos[]`, como el `FormData` de
  /// la web. Devuelve null si quedó guardada ([guardada]) o el aviso; lo que el servidor rechaza con su paso
  /// (`errores{campo: {paso, msg}}`) lleva a ese paso con el error en su sitio.
  Future<String?> guardar() async {
    if (guardando || b == null) return null;
    guardando = true;
    progreso = 0;
    _avisar();
    try {
      final r = exigirExito(await api.enviarConArchivos(
        base,
        campos: {'datos': jsonEncode(d)},
        archivos: [
          for (final a in docs) (campo: 'documentos[]', archivo: a.archivo, nombre: a.nombre, tipo: tipoDeArchivo(a.ext)),
          for (final a in fotos) (campo: 'fotos[]', archivo: a.archivo, nombre: a.nombre, tipo: tipoDeArchivo(a.ext)),
        ],
        alProgreso: (p) {
          progreso = p;
          _avisar();
        },
      ));
      guardada = r;
      sucio = false;
      _tLocal?.cancel();
      await local.guardar(_clave, '');
      guardando = false;
      _avisar();
      return null;
    } on ApiError catch (e) {
      guardando = false;
      final cuerpo = e.cuerpo;
      // El servidor dijo que no, con su porqué (422 por campo, 409 ya verificada, 423 un cierre pendiente…).
      if (e.status == 200 || (cuerpo != null && cuerpo.containsKey('success'))) {
        final errs = <String, String>{};
        var p = 4;
        for (final x in aMapa(cuerpo?['errores']).entries) {
          final m = aMapa(x.value);
          errs[x.key] = aTexto(m['msg']);
          final pp = aInt(m['paso']);
          if (pp >= 1 && pp < p) p = pp;
        }
        if (errs.isEmpty) errs['general'] = e.mensaje;
        errores = errs;
        paso = p;
        _avisar();
        return e.mensaje.isEmpty ? 'No se pudo guardar.' : e.mensaje;
      }
      _avisar();
      if (e.sinRed) return 'Sin conexión: no se guardó. Lo escrito sigue aquí; vuelve a intentarlo.';
      if (e.status == 413) return 'Los archivos pesan demasiado juntos: quita alguno y vuelve a guardar.';
      if (e.status >= 500) return 'El servidor no pudo guardarla (error ${e.status}).';
      return e.mensaje;
    }
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _tCalc?.cancel();
    // Lo último que se escribió, aunque se salga antes de la espera.
    final t = _tLocal;
    if (t != null && t.isActive) {
      t.cancel();
      if (guardada == null) unawaited(_escribirLocal());
    }
    super.dispose();
  }
}
