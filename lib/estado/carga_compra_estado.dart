import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';

// «Solicitud de carga de compra» del ⊞ (app 0.9.12, 30 oct 2026), la herramienta del chat web (`chat/carga_compra`):
// declarar lo que llegó del proveedor en cuatro pasos —proveedor, productos, fotos y revisar—. NO es otra solicitud:
// guarda con `SolicitudCargaController::store()` y los campos de su formulario (`App\Compras\SolicitudDelChat`, por
// `carga-compra` con el token), y su ficha llega al grupo «Cargas de compra» por las Reglas. Aquí no se calcula nada que
// guarde el servidor: lo único que se copia de la web es lo que ella hace sin preguntar —cuántas unidades son
// (`unidades`), cambiar de empaque conservándolas (`cambiarEmpaque`) y lo que se mira antes de pasar de paso
// (`erroresDe`, lo mismo que vuelve a mirar `store()`)—.
//
// Lo que se manda es el `S.d` de la web (las mismas claves y las líneas tal como las propuso el servidor, más lo
// editado), con los números como NÚMEROS: el servidor los escribe con el separador de la moneda para `store()`.

/// Cómo se nombra cada empaque: uno, varios y «cada bulto» (`EMP` de la web). 14 nov 2026, todo es bulto: la clave `caja`
/// (el bulto de la ficha) se escribe «bulto»; el bulto viejo (`bulto`) ya no se ofrece, pero una línea guardada así se
/// sigue leyendo.
const empaquesCarga = {
  'caja': ('bulto', 'bultos', 'cada bulto'),
  'bulto': ('bulto', 'bultos', 'cada bulto'),
  'unidad': ('unidad', 'unidades', 'unidad'),
};

/// Los títulos de los pasos, como la web.
const pasosCarga = ['Proveedor', 'Productos', 'Fotos', 'Revisar'];

/// Cuántas unidades son (`unidades` de la web): por unidad, las que llegaron; por caja o bulto, cajas × lo que trae.
double unidadesDe(Map<String, dynamic> l) =>
    aTexto(l['empaque']) == 'unidad' ? aNum(l['cajas']) : aNum(l['cajas']) * aNum(l['uds']);

/// Cambiar de empaque conserva las unidades: 3 cajas de 12 pasan a 36 unidades, y al revés se proponen las cajas. Lo que
/// traía la caja o el bulto se recuerda (`sugeridas`), para volver a él sin escribirlo otra vez (`cambiarEmpaque` de la
/// web).
void cambiarEmpaque(Map<String, dynamic> l, String tipo) {
  final total = unidadesDe(l);
  final sug = Map<String, dynamic>.of(aMapa(l['sugeridas']));
  if (aTexto(l['empaque']) != 'unidad' && aNum(l['uds']) > 1) sug[aTexto(l['empaque'])] = aNum(l['uds']);
  l['sugeridas'] = sug;
  l['empaque'] = tipo;
  if (tipo == 'unidad') {
    l['uds'] = 1;
    l['cajas'] = total > 0 ? total : 1;
    return;
  }
  final s = aNum(sug[tipo]);
  final uds = s > 1 ? s : (aNum(l['uds']) > 1 ? aNum(l['uds']) : 0.0);
  l['uds'] = uds;
  l['cajas'] = uds > 1 && total >= uds ? math.max(1, (total / uds + 1e-9).floor()) : 1;
}

/// Un archivo elegido: la factura o una foto de la mercancía, con el nombre con que se sube.
class ArchivoCarga {
  ArchivoCarga(this.archivo, this.nombre);

  final File archivo;
  final String nombre;

  String get ext => nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
  bool get esImagen => const ['jpg', 'jpeg', 'jfif', 'png', 'webp', 'gif', 'heic'].contains(ext);

  /// El tipo con que viaja la parte del formulario (el servidor también mira el contenido).
  String? get tipo => switch (ext) {
        'jpg' || 'jpeg' || 'jfif' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        'pdf' => 'application/pdf',
        _ => null,
      };
}

class CargaCompraEstado extends ChangeNotifier {
  CargaCompraEstado(this.api, {this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  bool cargando = false;
  String? error;

  /// Lo de `SolicitudDelChat::inicio`: ubicaciones, numero, empaques y limites.
  Map<String, dynamic>? inicio;

  int paso = 1;
  int? ubicacion;
  Map<String, dynamic>? proveedor;
  String correlativo = '';
  String notas = '';
  final lineas = <Map<String, dynamic>>[];
  final documentos = <ArchivoCarga>[];
  final fotos = <ArchivoCarga>[];

  /// Lo que falta en el paso que se quiso pasar (la clave del campo → el mensaje).
  Map<String, String> errores = const {};
  bool enviando = false;

  /// La solicitud que quedó (`{id, numero}`) y su mensaje.
  Map<String, dynamic>? enviada;
  String mensajeEnviada = '';

  late final Borrador? _borrador = local != null && miId > 0 ? Borrador(local, clave: 'u${miId}_borrador_carga_compra') : null;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  List<Map<String, dynamic>> get ubicaciones => aListaDeMapas(inicio?['ubicaciones']);
  Map<String, dynamic> get limites => aMapa(inicio?['limites']);
  int get maxDocs => aInt(limites['docs']) > 0 ? aInt(limites['docs']) : 4;
  int get maxFotos => aInt(limites['fotos']) > 0 ? aInt(limites['fotos']) : 10;
  int get minDocs => aInt(aMapa(limites['minimos'])['documentos']) > 0 ? aInt(aMapa(limites['minimos'])['documentos']) : 1;
  int get minFotos => aInt(aMapa(limites['minimos'])['fotos']) > 0 ? aInt(aMapa(limites['minimos'])['fotos']) : 1;
  int get maxBytes => aInt(limites['bytes']) > 0 ? aInt(limites['bytes']) : 5 * 1024 * 1024;
  int get maxNombre => aInt(limites['max_nombre']) > 0 ? aInt(limites['max_nombre']) : 150;
  List<String> get extDocumento => _lista(limites['ext_documento']);
  List<String> get extFoto => _lista(limites['ext_foto']);
  String get numero => aTexto(inicio?['numero']);

  static List<String> _lista(dynamic v) => v is List ? v.map((x) => aTexto(x).toLowerCase()).where((x) => x.isNotEmpty).toList() : const [];

  String nombreEmpaque(String clave) {
    final e = aMapa(inicio?['empaques']);
    return aTexto(e[clave]).isEmpty ? (clave.isEmpty ? '' : clave[0].toUpperCase() + clave.substring(1)) : aTexto(e[clave]);
  }

  Map<String, dynamic>? get ubicacionElegida {
    for (final u in ubicaciones) {
      if (aInt(u['id']) == ubicacion) return u;
    }
    return null;
  }

  double get totalUnidades => lineas.fold(0.0, (a, l) => a + unidadesDe(l));

  // ── Abrir ──────────────────────────────────────────────────

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      inicio = await api.get('/carga-compra/inicio');
      // Con una sola ubicación, ya va elegida (como `nuevo()` de la web); la de un borrador que ya no atiende, fuera.
      final ids = ubicaciones.map((u) => aInt(u['id'])).toSet();
      if (ubicacion != null && !ids.contains(ubicacion)) ubicacion = null;
      if (ubicacion == null && ids.length == 1) ubicacion = ids.first;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  // ── El borrador (sin señal o si Android cierra la app, lo escrito y los archivos se quedan) ──

  bool get hayAlgo => proveedor != null || lineas.isNotEmpty || correlativo.trim().isNotEmpty || notas.trim().isNotEmpty || documentos.isNotEmpty || fotos.isNotEmpty;

  Future<Map<String, dynamic>?> leerBorrador() async {
    final b = _borrador;
    if (b == null) return null;
    final d = await b.leer();
    if (d == null) return null;
    if (d['vale'] != true) {
      await b.descartar();
      return null;
    }
    return d;
  }

  void restaurar(Map<String, dynamic> d) {
    ubicacion = d['ubicacion'] is num ? aInt(d['ubicacion']) : null;
    proveedor = d['proveedor'] is Map<String, dynamic> ? d['proveedor'] as Map<String, dynamic> : null;
    correlativo = aTexto(d['correlativo']);
    notas = aTexto(d['notas']);
    lineas
      ..clear()
      ..addAll(aListaDeMapas(d['lineas']).map((l) => Map<String, dynamic>.of(l)));
    ArchivoCarga? archivo(dynamic x) {
      final m = aMapa(x);
      final ruta = aTexto(m['ruta']);
      return Borrador.queExisten([ruta]).isEmpty ? null : ArchivoCarga(File(ruta), aTexto(m['nombre']));
    }

    documentos
      ..clear()
      ..addAll((d['documentos'] is List ? d['documentos'] as List : const []).map(archivo).whereType<ArchivoCarga>());
    fotos
      ..clear()
      ..addAll((d['fotos'] is List ? d['fotos'] as List : const []).map(archivo).whereType<ArchivoCarga>());
  }

  Future<void> descartarBorrador() async {
    await _borrador?.descartar();
  }

  Map<String, dynamic> _datosDelBorrador() => {
        'vale': hayAlgo,
        'ubicacion': ubicacion,
        'proveedor': proveedor,
        'correlativo': correlativo,
        'notas': notas,
        'lineas': lineas,
        'documentos': [for (final a in documentos) {'ruta': a.archivo.path, 'nombre': a.nombre}],
        'fotos': [for (final a in fotos) {'ruta': a.archivo.path, 'nombre': a.nombre}],
      };

  /// Un cambio: se repinta y se guarda en el teléfono dentro de medio segundo.
  void cambio() {
    if (enviada == null) _borrador?.guardarPronto(_datosDelBorrador);
    _avisar();
  }

  /// Una copia del archivo en la carpeta del borrador (la cámara y el selector lo dejan en la caché, que Android vacía).
  Future<File> copiar(File f) async {
    final b = _borrador;
    if (b == null) return f;
    try {
      return File(await b.copiar(f.path));
    } catch (_) {
      return f;
    }
  }

  // ── Los buscadores y la línea propuesta (los del chat web) ──

  Future<List<Map<String, dynamic>>> buscarProveedores(String q) async =>
      q.trim().length < 2 ? const [] : aListaDeMapas((await api.get('/carga-compra/proveedores', query: {'q': q.trim()}))['proveedores']);

  Future<List<Map<String, dynamic>>> buscarProductos(String q) async =>
      q.trim().length < 2 ? const [] : aListaDeMapas((await api.get('/carga-compra/productos', query: {'q': q.trim()}))['productos']);

  /// Agrega el producto con la línea que propone el servidor (caja o bulto si se sabe cuánto trae) y devuelve su índice.
  /// Si ya estaba, el suyo, sin repetirlo.
  Future<int> agregar(int variationId) async {
    final ya = lineas.indexWhere((l) => aInt(l['variation_id']) == variationId);
    if (ya >= 0) return ya;
    final r = await api.get('/carga-compra/linea', query: {'variation_id': '$variationId'});
    lineas.add(Map<String, dynamic>.of(aMapa(r['linea'])));
    errores = const {};
    cambio();
    return lineas.length - 1;
  }

  void quitarLinea(int i) {
    if (i < 0 || i >= lineas.length) return;
    lineas.removeAt(i);
    cambio();
  }

  // ── Los archivos ───────────────────────────────────────────

  /// ¿Se puede agregar? Null si sí; si no, por qué (lo que mira `store()`: extensión, tamaño y nombre).
  String? problemaDe(ArchivoCarga a, {required bool documento}) {
    final permitidas = documento ? {...extDocumento, ...extFoto} : extFoto;
    if (permitidas.isNotEmpty && !permitidas.contains(a.ext)) {
      return documento ? 'La factura va como PDF o como foto.' : 'Esa foto no se puede subir: ${a.ext.isEmpty ? 'no tiene tipo' : '.${a.ext}'}.';
    }
    final bytes = a.archivo.existsSync() ? a.archivo.lengthSync() : 0;
    if (bytes > maxBytes) return '«${a.nombre}» pesa más de ${(maxBytes / 1024 / 1024).toStringAsFixed(0)} MB.';
    return null;
  }

  /// El nombre con que se sube, dentro del tope del servidor (sin perder la extensión).
  String nombreCorto(String nombre) {
    if (nombre.length <= maxNombre) return nombre;
    final ext = nombre.contains('.') ? '.${nombre.split('.').last}' : '';
    return nombre.substring(0, math.max(1, maxNombre - ext.length)) + ext;
  }

  // ── Los pasos ──────────────────────────────────────────────

  /// Lo que falta en el paso [p] (`erroresDe` de la web).
  Map<String, String> erroresDe(int p) {
    final e = <String, String>{};
    if (p == 1) {
      if (ubicacion == null) e['ubicacion'] = 'Elige dónde llegó la mercancía.';
      if (proveedor == null) e['proveedor'] = 'Elige el proveedor.';
    }
    if (p == 2) {
      if (lineas.isEmpty) e['lineas'] = 'Agrega al menos un producto.';
      for (var i = 0; i < lineas.length; i++) {
        final l = lineas[i];
        final emp = aTexto(l['empaque']);
        if (!(aNum(l['cajas']) > 0)) {
          e['linea_$i'] = 'Falta cuántos llegaron.';
        } else if (emp != 'unidad' && !(aNum(l['uds']) > 1)) {
          e['linea_$i'] = '¿Cuántas unidades trae ${(empaquesCarga[emp] ?? empaquesCarga['caja']!).$3}?';
        }
      }
    }
    if (p == 3) {
      if (documentos.length < minDocs) e['docs'] = 'Falta la factura o nota de entrega: tómale una foto o adjunta el PDF.';
      if (fotos.length < minFotos) e['fotos'] = 'Falta al menos una foto de la mercancía.';
    }
    return e;
  }

  /// Pasa al siguiente si el de ahora está completo. Devuelve el primer error, o null si pasó.
  String? siguiente() {
    final e = erroresDe(paso);
    errores = e;
    if (e.isNotEmpty) {
      _avisar();
      return e.values.first;
    }
    if (paso < pasosCarga.length) paso++;
    _avisar();
    return null;
  }

  /// Vuelve un paso; false si ya está en el primero (entonces se sale).
  bool atras() {
    if (paso <= 1 || enviada != null) return false;
    errores = const {};
    paso--;
    _avisar();
    return true;
  }

  void irA(int p) {
    if (p < 1 || p > pasosCarga.length || p >= paso || enviada != null) return;
    errores = const {};
    paso = p;
    _avisar();
  }

  /// Lo que viaja en `datos`: el `S.d` de la web.
  @visibleForTesting
  Map<String, dynamic> datos() => {
        'location_id': ubicacion,
        'contact_id': aInt(proveedor?['id']),
        'proveedor': proveedor,
        'correlativo': correlativo.trim(),
        'notas': notas.trim(),
        'lineas': lineas,
      };

  /// Envía la solicitud con sus archivos. Null si quedó; si no, el mensaje (y vuelve al paso del problema, como la web).
  Future<String?> enviar({void Function(double)? alProgreso}) async {
    if (enviando) return null;
    for (var p = 1; p <= 3; p++) {
      final e = erroresDe(p);
      if (e.isNotEmpty) {
        paso = p;
        errores = e;
        _avisar();
        return e.values.first;
      }
    }
    enviando = true;
    errores = const {};
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/carga-compra',
        campos: {'datos': jsonEncode(datos())},
        archivos: [
          for (final a in documentos) (campo: 'documentos[]', archivo: a.archivo, nombre: nombreCorto(a.nombre), tipo: a.tipo),
          for (final a in fotos) (campo: 'fotos[]', archivo: a.archivo, nombre: nombreCorto(a.nombre), tipo: a.tipo),
        ],
        alProgreso: alProgreso,
      );
      enviando = false;
      if (r['ok'] == false) return _fallo(aTexto(r['msg']));
      enviada = aMapa(r['solicitud']);
      mensajeEnviada = aTexto(r['msg']).isEmpty ? 'Solicitud ${aTexto(enviada?['numero'])} enviada.' : aTexto(r['msg']);
      await _borrador?.descartar();
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      if (e.sinRed) {
        _avisar();
        return 'Sin conexión: no se envió. Lo escrito sigue aquí; vuelve a intentarlo.';
      }
      if (e.status == 413) {
        _avisar();
        return 'Las fotos pesan demasiado juntas: quita alguna y vuelve a enviar.';
      }
      return _fallo(e.mensaje);
    }
  }

  /// El mensaje de `store()` lleva al paso de lo que falló (lo mismo que adivina la web por sus palabras).
  String _fallo(String msg) {
    final m = msg.isEmpty ? 'No se pudo enviar la solicitud.' : msg;
    final t = m.toLowerCase();
    if (RegExp(r'documento|foto|archivo|mb').hasMatch(t)) {
      paso = 3;
      errores = {(t.contains('foto') && !t.contains('documento')) ? 'fotos' : 'docs': m};
    } else if (RegExp(r'producto|línea|linea|unidad|caja|bulto').hasMatch(t)) {
      paso = 2;
      errores = {'lineas': m};
    } else if (RegExp(r'proveedor|ubicaci').hasMatch(t)) {
      paso = 1;
      errores = {t.contains('proveedor') ? 'proveedor' : 'ubicacion': m};
    } else {
      paso = 4;
      errores = {'general': m};
    }
    _avisar();
    return m;
  }

  /// «Hacer otra solicitud»: de cero, con la misma ubicación si solo hay una.
  void otra() {
    paso = 1;
    proveedor = null;
    correlativo = '';
    notas = '';
    lineas.clear();
    documentos.clear();
    fotos.clear();
    errores = const {};
    enviada = null;
    mensajeEnviada = '';
    if (ubicaciones.length != 1) ubicacion = null;
    abrir();
  }

  /// Al cerrar la pantalla: lo pendiente se guarda ya, sin esperar el medio segundo.
  void cerrar() {
    final b = _borrador;
    if (b != null) {
      if (enviada == null && hayAlgo) unawaited(b.guardar(_datosDelBorrador()));
      b.cerrar();
    }
    _cerrado = true;
  }
}
