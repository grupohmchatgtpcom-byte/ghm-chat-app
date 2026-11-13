import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/conteo.dart';
import '../modelos/util.dart';

// Contar inventario desde el teléfono (app 0.9.8, 29 oct 2026), como la pantalla de la web (`chat/conteo_contar.blade.php`).
// No hay servidor propio: guarda, sube las fotos y busca por las MISMAS rutas de la captura web (`InventoryCountController`,
// con el token), con los mismos campos, así que lo contado aquí se ve en la web y al revés. Tres reglas que no se ven de un
// vistazo:
// - `store()` BORRA Y REHACE todas las líneas en cada guardado: se guarda la lista entera, con espera y una firma para no
//   guardar si nada cambió. Un conteo que ya no está abierto no lo toca: contesta «No se encontró el conteo #N abierto…» y
//   aquí se deja de guardar.
// - El conteo nuevo lleva su marca (`client_token`): si se pierde la respuesta del primer guardado (sin señal en el
//   depósito), el reintento sigue el conteo que ya nació en vez de crear otro.
// - Lo que no llegó al sistema queda en el teléfono (`AlmacenLocal`, por usuario y conteo) y se ofrece recuperarlo al
//   volver. Mientras no se decide, no se cuenta: lo pisaría.

/// Una foto de una línea: su ruta (la que guarda `store()`) y cuándo se tomó, como la estampa el servidor.
class FotoConteo {
  const FotoConteo(this.path, [this.fecha = '']);

  final String path;
  final String fecha;

  Map<String, dynamic> aMapa() => {'path': path, 'fecha': fecha};
}

/// Un producto contado, con lo que `store()` espera y lo que se pinta.
///
/// [contado] null es «en blanco, todavía sin contar» y el 0 es un conteo de verdad, «no hay ninguno» (29 oct 2026,
/// Marcos: con 13 en el sistema quedan −13). Hasta ese día el 0 hacía de «falta contarlo» y no dejaba terminar.
class LineaConteo {
  LineaConteo({
    required this.productId,
    required this.variationId,
    required this.sistema,
    required this.contado,
    this.observacion = '',
    List<FotoConteo>? fotos,
    this.nombre = '',
    this.sku = '',
    this.unidad = '',
    this.marca = '',
    this.categoria = '',
    this.precio = 0,
    this.imagen = '',
  }) : fotos = fotos ?? <FotoConteo>[];

  /// Lo que trae el conteo abierto (`ConteoEnMiPanel::paraContar`): las rutas de sus fotos y, aparte, su hora.
  factory LineaConteo.deServidor(Map<String, dynamic> l) {
    final fechas = {for (final m in aListaDeMapas(l['miniaturas'])) aTexto(m['path']): aTexto(m['fecha'])};
    final rutas = l['fotos'] is List ? (l['fotos'] as List).map(aTexto).where((p) => p.isNotEmpty) : const <String>[];
    return LineaConteo(
      productId: aInt(l['product_id']),
      variationId: aInt(l['variation_id']),
      sistema: r4(aNum(l['system_qty_snapshot'])),
      contado: _cantidad(l['counted_qty']),
      observacion: aTexto(l['observacion']),
      fotos: [for (final p in rutas) FotoConteo(p, fechas[p] ?? '')],
      nombre: aTexto(l['nombre']),
      sku: aTexto(l['sku']),
      unidad: aTexto(l['unidad']),
      marca: aTexto(l['marca']),
      categoria: aTexto(l['categoria']),
      precio: aNum(l['precio']),
      imagen: aTexto(l['imagen']),
    );
  }

  /// De lo que devuelven el buscador por código y la lista de la tienda: el sistema, tal como está al agregarlo. Lo
  /// escaneado nace en 1 (está en la mano); lo elegido de la lista, en blanco ([cuantos] null) hasta poner cuántos hay.
  factory LineaConteo.deProducto(Map<String, dynamic> p, double? cuantos) => LineaConteo(
        productId: aInt(p['product_id']),
        variationId: aInt(p['variation_id']),
        sistema: r4(aNum(p['qty_available'])),
        contado: cuantos == null ? null : r4(cuantos),
        nombre: aTexto(p['name']),
        sku: aTexto(p['sku']),
        unidad: aTexto(p['unit']),
        marca: aTexto(p['marca']),
        categoria: aTexto(p['categoria']),
        precio: aNum(p['sell_price']),
        imagen: aTexto(p['imagen']),
      );

  factory LineaConteo.deBorrador(Map<String, dynamic> l) => LineaConteo(
        productId: aInt(l['product_id']),
        variationId: aInt(l['variation_id']),
        sistema: r4(aNum(l['sistema'])),
        contado: _cantidad(l['contado']),
        observacion: aTexto(l['observacion']),
        fotos: [for (final f in aListaDeMapas(l['fotos'])) if (aTexto(f['path']).isNotEmpty) FotoConteo(aTexto(f['path']), aTexto(f['fecha']))],
        nombre: aTexto(l['nombre']),
        sku: aTexto(l['sku']),
        unidad: aTexto(l['unidad']),
        marca: aTexto(l['marca']),
        categoria: aTexto(l['categoria']),
        precio: aNum(l['precio']),
        imagen: aTexto(l['imagen']),
      );

  /// Lo contado tal como viene (null o vacío = en blanco).
  static double? _cantidad(dynamic v) {
    final n = aNumONulo(v);
    return n == null ? null : r4(n);
  }

  final int productId;
  final int variationId;
  final double sistema;
  double? contado;
  String observacion;

  /// En blanco: todavía sin contar. No deja terminar.
  bool get sinContar => contado == null;
  final List<FotoConteo> fotos;
  final String nombre;
  final String sku;
  final String unidad;
  final String marca;
  final String categoria;
  final double precio;

  /// La foto del producto (`/uploads/img/…`, relativa); vacía si no tiene o no se sabe todavía ([ConteoContarEstado.imagenDe]).
  final String imagen;

  /// Sin contar no tiene diferencia todavía (ni falta ni sobra), como el servidor.
  double get diferencia {
    final c = contado;
    return c == null ? 0 : r4(c - sistema);
  }

  /// Lo que manda `store()` de esta línea (`lines[i]`), con las fotos como sus rutas. En blanco va null: con la marca
  /// `cantidad_en_blanco` del guardado, el servidor lo guarda sin contar y el 0 como 0.
  Map<String, dynamic> paraGuardar() => {
        'product_id': productId,
        'variation_id': variationId,
        'system_qty_snapshot': r4(sistema),
        'counted_qty': contado == null ? null : r4(contado!),
        'observacion': observacion.trim(),
        'fotos': [for (final f in fotos) f.path],
      };

  Map<String, dynamic> aBorrador() => {
        'product_id': productId,
        'variation_id': variationId,
        'sistema': sistema,
        'contado': contado,
        'observacion': observacion,
        'fotos': [for (final f in fotos) f.aMapa()],
        'nombre': nombre,
        'sku': sku,
        'unidad': unidad,
        'marca': marca,
        'categoria': categoria,
        'precio': precio,
        'imagen': imagen,
      };
}

/// En qué está la pantalla.
enum EtapaContar { cargando, error, tienda, contando, terminado, cerrado, bloqueado }

/// Las cuentas de lo contado (`resumen` de la web): faltante y sobrante en unidades y al precio del conteo.
class ResumenConteo {
  int productos = 0;
  double unidades = 0;
  int faltantes = 0;
  double faltanU = 0;
  double faltanM = 0;
  int sobrantes = 0;
  double sobranU = 0;
  double sobranM = 0;
  int exactos = 0;

  double get neta => ((sobranM - faltanM) * 100).round() / 100;
}

class ConteoContarEstado extends ChangeNotifier {
  ConteoContarEstado({required this.api, AlmacenLocal? local, this.miId = 0, int? id})
      : local = local ?? AlmacenEnMemoria(),
        _idPedido = id;

  final Api api;
  final AlmacenLocal local;

  /// De quién es lo guardado en el teléfono: el teléfono puede ser de la tienda.
  final int miId;

  /// El conteo que se pidió seguir (null: uno nuevo).
  int? _idPedido;

  EtapaContar etapa = EtapaContar.cargando;
  String error = '';
  bool errorSinRed = false;

  /// Con dos conteos en «Contando» no se abre uno nuevo (12 nov 2026, `App\Conteos\TopeContando`): el servidor contesta
  /// 403 con cuáles son (`ConteoEnMiPanel::paraContar`), y la pantalla lo dice así, no como un error.
  bool errorDeTope = false;

  /// Donde se puede empezar uno nuevo: `{id, nombre (con el código), tienda (a secas), cuenta_por_empaque}`.
  List<Map<String, dynamic>> ubicaciones = const [];

  /// Los conteos abiertos de quien mira (para no empezar otro en la misma tienda): `{id, numero, ubicacion_id, productos, hace}`.
  List<Map<String, dynamic>> abiertos = const [];

  int? id;
  String marca = '';
  Map<String, dynamic>? ubicacion;
  String notas = '';
  List<LineaConteo> lineas = [];

  /// Operaciones sigue el conteo abierto de otro analista: cada guardado de aquí rehace TODAS sus líneas.
  bool esMio = true;
  String supervisor = '';

  /// Lo que no llegó al sistema, guardado en el teléfono y por decidir (recuperarlo o descartarlo).
  Map<String, dynamic>? borrador;

  String msgBloqueo = '';
  String msgCerrado = '';
  String msgFin = '';
  ResumenConteo? resumenFin;

  /// Los productos de la tienda con stock que el conteo todavía no tiene (`conteo.de_la_tienda`, 10 nov 2026, la herramienta
  /// del chat): los de «Buscar». Null si no se sabe (un conteo nuevo, o un servidor de antes). Aquí se lleva la cuenta: uno
  /// menos al agregar un producto que el sistema tiene, uno más al quitarlo.
  int? deLaTienda;

  /// Los grupos donde sale la ficha al terminar (`grupos_ficha`, las Reglas de `conteo.terminado`).
  List<String> gruposFicha = const [];
  bool terminando = false;

  /// «💾 Guardar borrador» en curso (12 nov 2026).
  bool enviandoBorrador = false;

  /// Lo que dijo el último guardado con `soporte` (`enviado`, `reciente`, `sin_grupo`…), vacío si no lo dijo.
  String _soporte = '';

  // El guardado.
  Timer? _timer;
  Timer? _reintento;
  Timer? _tBorrador;
  Future<bool>? _enCurso;
  bool _otraVez = false;
  String _firmaGuardada = '';
  String horaGuardado = '';
  ApiError? errorGuardar;
  int _fallos = 0;
  bool _cerrado = false;

  bool get guardando => _enCurso != null;
  int get ubicacionId => aInt(ubicacion?['id']);
  bool get porEmpaque => aBool(ubicacion?['cuenta_por_empaque']);
  String get nombreTienda => aTexto(ubicacion?['tienda']).isNotEmpty ? aTexto(ubicacion?['tienda']) : aTexto(ubicacion?['nombre']);
  String get titulo => id != null ? 'Conteo #$id' : 'Nuevo conteo';

  @override
  void dispose() {
    _cerrado = true;
    _timer?.cancel();
    _reintento?.cancel();
    _tBorrador?.cancel();
    super.dispose();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  // ── Abrir ───────────────────────────────────────────────────────

  /// Lo que la pantalla trae al abrir (`mi-panel/conteos/contar[/id]`): las tiendas y, con número, el conteo para
  /// seguirlo. Si no se puede (sin «Contar», ajeno, cerrado), el porqué.
  Future<void> abrir() async {
    etapa = EtapaContar.cargando;
    error = '';
    errorDeTope = false;
    _avisar();
    final pedido = _idPedido;
    try {
      final r = exigirExito(await api.get(pedido == null ? '/mi-panel/conteos/contar' : '/mi-panel/conteos/contar/$pedido'));
      ubicaciones = aListaDeMapas(r['ubicaciones']);
      gruposFicha = [
        if (r['grupos_ficha'] is List)
          for (final g in r['grupos_ficha'] as List)
            if (aTexto(g).trim().isNotEmpty) aTexto(g).trim(),
      ];
      final c = aMapa(r['conteo']);
      final bloqueo = aTexto(r['bloqueo']);
      if (c.isNotEmpty) {
        _ponerConteo(c);
      } else {
        id = null;
        marca = _nuevaMarca();
        ubicacion = null;
        notas = '';
        lineas = [];
        esMio = true;
        supervisor = '';
        _firmaGuardada = '';
        deLaTienda = null;
      }
      if (bloqueo.isNotEmpty) {
        msgBloqueo = bloqueo;
        etapa = EtapaContar.bloqueado;
        _avisar();
        return;
      }
      etapa = c.isNotEmpty ? EtapaContar.contando : EtapaContar.tienda;
      borrador = await _leerBorrador(id);
      // Lo del teléfono que ya es lo mismo que tiene el sistema no se ofrece: se borra.
      final b = borrador;
      if (b != null && id != null && _firmaDe(aInt(aMapa(b['ubicacion'])['id']), aTexto(b['notas']), _lineasDe(b)) == _firmaGuardada) {
        borrador = null;
        unawaited(_borrarBorrador(id));
      }
      _avisar();
      if (etapa == EtapaContar.tienda) unawaited(_cargarAbiertos());
    } on ApiError catch (e) {
      etapa = EtapaContar.error;
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      errorSinRed = e.sinRed || e.status >= 500;
      errorDeTope = pedido == null && e.status == 403 && e.mensaje.contains('«Contando»');
      _avisar();
    }
  }

  void _ponerConteo(Map<String, dynamic> c) {
    id = aInt(c['id']) > 0 ? aInt(c['id']) : null;
    marca = '';
    ubicacion = {
      'id': aInt(c['ubicacion_id']),
      'nombre': aTexto(c['tienda']),
      'tienda': aTexto(c['tienda']),
      'cuenta_por_empaque': aBool(c['cuenta_por_empaque']),
    };
    notas = aTexto(c['notas']);
    lineas = [for (final l in aListaDeMapas(c['lineas'])) LineaConteo.deServidor(l)];
    esMio = c['es_mio'] != false;
    supervisor = aTexto(c['supervisor']);
    _firmaGuardada = _firma();
    deLaTienda = c['de_la_tienda'] == null ? null : aInt(c['de_la_tienda']);
  }

  /// Los conteos abiertos de quien mira, para avisar antes de empezar otro en la misma tienda. Sin la lista se empieza igual.
  Future<void> _cargarAbiertos() async {
    try {
      final r = exigirExito(await api.get('/mi-panel/conteos/datos', query: {'vista': 'contando'}));
      abiertos = [
        for (final it in aListaDeMapas(r['items']))
          if (it['es_mio'] == true && aTexto(aMapa(it['estado'])['clave']) == 'abierto') it,
      ];
      _avisar();
    } on ApiError {
      // Sin la lista se empieza igual.
    }
  }

  /// El conteo abierto de quien mira en esa tienda, si tiene uno.
  Map<String, dynamic>? abiertoEn(int ubicacionId) => abiertos.where((it) => aInt(it['ubicacion_id']) == ubicacionId).firstOrNull;

  /// Empieza uno nuevo en esa tienda.
  void empezarEn(Map<String, dynamic> u) {
    id = null;
    marca = _nuevaMarca();
    ubicacion = Map<String, dynamic>.from(u);
    notas = '';
    lineas = [];
    esMio = true;
    _firmaGuardada = '';
    errorGuardar = null;
    deLaTienda = null;
    etapa = EtapaContar.contando;
    _avisar();
  }

  /// Sigue otro conteo (el abierto que ya tenía en esa tienda).
  Future<void> seguir(int otro) async {
    _idPedido = otro;
    await abrir();
  }

  /// Vuelve a elegir la tienda, mientras no se haya contado nada.
  void cambiarTienda() {
    if (id != null || lineas.isNotEmpty) return;
    ubicacion = null;
    etapa = EtapaContar.tienda;
    _avisar();
    unawaited(_cargarAbiertos());
  }

  // ── Las líneas ──────────────────────────────────────────────────

  LineaConteo? lineaDe(int variationId) => lineas.where((l) => l.variationId == variationId).firstOrNull;

  // ── Las fotos de los productos ──────────────────────────────────

  /// Las fotos de producto que no trajo la línea: la lista de la tienda y el buscador por código salen de
  /// `InventoryCountController`, que no las da, y se piden aparte (`mi-panel/conteos/imagenes`). Vacía = no tiene.
  final Map<int, String> imagenes = {};

  /// La foto de un producto de la lista o de una línea: la suya, o la que se pidió aparte.
  String imagenDe(int variationId, [String propia = '']) => propia.isNotEmpty ? propia : (imagenes[variationId] ?? '');

  /// Pide las que faltan (300 por vez). Sin red o con un servidor de antes, se queda sin ellas: la pantalla pinta el hueco.
  Future<void> traerImagenes(Iterable<int> variaciones) async {
    final faltan = variaciones.where((v) => v > 0 && !imagenes.containsKey(v)).toSet().toList();
    for (var i = 0; i < faltan.length; i += 300) {
      final tramo = faltan.sublist(i, min(i + 300, faltan.length));
      try {
        final r = await api.get('/mi-panel/conteos/imagenes', query: {'v': tramo.join(',')});
        final m = aMapa(r['imagenes']);
        for (final v in tramo) {
          imagenes[v] = aTexto(m['$v']);
        }
      } catch (_) {
        return;
      }
    }
    if (faltan.isNotEmpty) _avisar();
  }

  /// Agrega un producto contado. Si ya estaba (se agregó por otra vía), se suma a lo que había y no se repite la línea.
  /// Devuelve la línea donde quedó y si ya estaba.
  ({LineaConteo linea, bool yaEstaba}) agregar(LineaConteo l) {
    final ya = lineaDe(l.variationId);
    if (ya != null) {
      // En blanco cuenta como 0 al sumar; dos en blanco siguen en blanco.
      ya.contado = ya.contado == null && l.contado == null ? null : r4((ya.contado ?? 0) + (l.contado ?? 0));
      ya.fotos.addAll(l.fotos);
      if (l.observacion.trim().isNotEmpty) {
        ya.observacion = ya.observacion.trim().isEmpty ? l.observacion.trim() : '${ya.observacion.trim()} · ${l.observacion.trim()}';
      }
      lineas
        ..remove(ya)
        ..add(ya);
      _programar(150);
      return (linea: ya, yaEstaba: true);
    }
    lineas.add(l);
    // Uno de la lista de la tienda (con stock en el sistema) ya no está «sin agregar».
    final d = deLaTienda;
    if (d != null && l.sistema != 0) deLaTienda = max(0, d - 1);
    _programar(150);
    if (l.imagen.isEmpty) unawaited(traerImagenes([l.variationId]));
    return (linea: l, yaEstaba: false);
  }

  /// Uno más o uno menos (nunca por debajo de 0). Desde el blanco, «+» deja 1 y «−» deja 0, como la web.
  void cambiar(LineaConteo l, double delta) => poner(l, (l.contado ?? 0) + delta);

  /// La cantidad escrita; null la deja en blanco (sin contar).
  void poner(LineaConteo l, double? cantidad) {
    l.contado = cantidad == null ? null : max(0, r4(cantidad));
    _programar(800);
  }

  void ponerObservacion(LineaConteo l, String texto) {
    l.observacion = texto;
    _programar(1200);
  }

  void ponerNotas(String texto) {
    notas = texto;
    if (lineas.isNotEmpty) _programar(1200);
  }

  /// Quita un producto. El conteo que ya tiene número no puede quedar vacío (`store()` pide al menos una línea): el porqué.
  String? quitar(LineaConteo l) {
    if (id != null && lineas.length == 1) return 'El conteo no puede quedar vacío: agrega otro producto antes de quitar este.';
    lineas.remove(l);
    final d = deLaTienda;
    if (d != null && l.sistema != 0) deLaTienda = d + 1;
    if (lineas.isNotEmpty) {
      _programar(300);
    } else {
      unawaited(_borrarBorrador(id));
      _avisar();
    }
    return null;
  }

  void agregarFoto(LineaConteo l, FotoConteo f) {
    l.fotos.add(f);
    if (lineas.contains(l)) _programar(400);
  }

  void quitarFoto(LineaConteo l, FotoConteo f) {
    l.fotos.remove(f);
    if (lineas.contains(l)) _programar(400);
  }

  /// Vuelve a poner una foto quitada (el «Deshacer» del aviso), en su sitio.
  void devolverFoto(LineaConteo l, FotoConteo f, int i) {
    if (l.fotos.contains(f)) return;
    l.fotos.insert(min(i, l.fotos.length), f);
    if (lineas.contains(l)) _programar(400);
  }

  ResumenConteo resumen() {
    final r = ResumenConteo()..productos = lineas.length;
    for (final l in lineas) {
      // Sin contar: ni faltante ni sobrante todavía.
      final c = l.contado;
      if (c == null) continue;
      r.unidades = r4(r.unidades + c);
      final d = l.diferencia;
      if (d < 0) {
        r.faltantes++;
        r.faltanU = r4(r.faltanU - d);
        r.faltanM += -d * l.precio;
      } else if (d > 0) {
        r.sobrantes++;
        r.sobranU = r4(r.sobranU + d);
        r.sobranM += d * l.precio;
      } else {
        r.exactos++;
      }
    }
    r.faltanM = (r.faltanM * 100).round() / 100;
    r.sobranM = (r.sobranM * 100).round() / 100;
    return r;
  }

  /// Lo que no deja terminar (las reglas de la pantalla de contar, que el servidor vuelve a mirar): en blanco (sin
  /// contar; el 0 sí vale) o sin foto.
  List<LineaConteo> get sinContar => [for (final l in lineas) if (l.sinContar) l];

  List<LineaConteo> get sinFoto => [for (final l in lineas) if (l.fotos.isEmpty) l];

  /// Lista para terminar: con su cantidad (el 0 vale) Y su foto (`AvisoConteo::faltaParaTerminar`).
  static bool estaLista(LineaConteo l) => l.contado != null && l.fotos.isNotEmpty;

  int get listos => lineas.where(estaLista).length;

  // ── Buscar y la foto ────────────────────────────────────────────

  /// La lista de la tienda (`listStockProducts`): los que tienen stock, sin los ya contados (se excluyen en el servidor:
  /// el límite de 50 no se llena con ellos). Desde e33a4435 (29 oct 2026) el servidor no ofrece lo que tiene stock 0 ni
  /// sin fila de stock (los negativos sí): un sobrante entra por su código ([buscarCodigo]), que sí lo encuentra.
  Future<List<Map<String, dynamic>>> productos(String term) async {
    final r = await api.postJson('/inventory-counts/stock-products', {
      'location_id': ubicacionId,
      'term': term.trim(),
      'exclude': [for (final l in lineas) l.variationId],
    });
    return aListaDeMapas(r['results']);
  }

  /// El producto de un código de barras o SKU (`searchProduct`, exacto y si no, por nombre). Null si no hay ninguno.
  Future<Map<String, dynamic>?> buscarCodigo(String term) async {
    final r = await api.postJson('/inventory-counts/search-product', {'location_id': ubicacionId, 'term': term.trim()});
    return r['success'] == true ? r : null;
  }

  /// Sube una foto (`uploadPhoto`, multipart con `foto`): el servidor la achica, le estampa la hora y da su ruta.
  Future<FotoConteo> subirFoto(File archivo) async {
    try {
      final r = exigirExito(await api.formulario('/inventory-counts/upload-photo',
          campos: const {}, archivo: archivo, campoArchivo: 'foto', nombre: 'foto.jpg', tipo: 'image/jpeg'));
      final path = aTexto(r['path']);
      if (path.isEmpty) throw ApiError(200, 'El sistema no devolvió la foto.');
      return FotoConteo(path, aTexto(r['subida_at']));
    } on ApiError catch (e) {
      if (e.status == 423) _bloquear(e.mensaje);
      rethrow;
    }
  }

  // ── Guardar ─────────────────────────────────────────────────────

  static String _firmaDe(int ubicacionId, String notas, List<LineaConteo> lineas) =>
      jsonEncode([ubicacionId, notas.trim(), [for (final l in lineas) l.paraGuardar()]]);

  String _firma() => _firmaDe(ubicacionId, notas, lineas);

  bool get difiere => lineas.isNotEmpty && _firma() != _firmaGuardada;

  /// Hay algo contado que todavía no está en el sistema.
  bool get sucio => etapa == EtapaContar.contando && difiere;

  void _programar([int ms = 1200]) {
    if (etapa != EtapaContar.contando || borrador != null) {
      _avisar();
      return;
    }
    _programarBorrador();
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ms), () {
      _timer = null;
      guardarYa();
    });
    _avisar();
  }

  /// Guarda ya la lista entera. Si hay un guardado en curso, se repite al terminar.
  Future<bool> guardarYa() => _guardar();

  /// Con [soporte] (el de «Guardar borrador»), guarda lo que hay aunque no haya nada pendiente y con la marca `soporte`:
  /// el servidor publica su soporte en el grupo del conteo. Va después del guardado que esté en curso, nunca a la vez:
  /// `store()` rehace todas las líneas.
  Future<bool> _guardar({bool soporte = false}) async {
    if (etapa != EtapaContar.contando || borrador != null) return false;
    _timer?.cancel();
    _timer = null;
    final enCurso = _enCurso;
    if (enCurso != null) {
      if (!soporte) {
        _otraVez = true;
        return enCurso;
      }
      await enCurso;
      return _guardar(soporte: true);
    }
    if (ubicacion == null || lineas.isEmpty) return true;
    if (!sucio && !soporte) {
      errorGuardar = null;
      _avisar();
      return true;
    }
    final completo = Completer<bool>();
    _enCurso = completo.future;
    _avisar();
    final f = _firma();
    final sinNumero = id == null;
    final datos = <String, dynamic>{
      'inventory_count_id': id,
      'location_id': ubicacionId,
      'notes': notas.trim().isEmpty ? null : notas.trim(),
      'lines': [for (final l in lineas) l.paraGuardar()],
      if (sinNumero && marca.isNotEmpty) 'client_token': marca,
      // Aquí el blanco (null) es «sin contar» y el 0, «no hay ninguno» (29 oct 2026, e33a4435 del servidor): sin esta
      // marca, `store()` lee el 0 como las pantallas de antes y lo guarda en blanco, sin ningún error.
      'cantidad_en_blanco': 1,
      if (soporte) 'soporte': 1,
    };
    var ok = false;
    try {
      final r = exigirExito(await api.postJson('/inventory-counts', datos));
      errorGuardar = null;
      _fallos = 0;
      final nuevo = aInt(r['inventory_count_id']);
      if (nuevo > 0) id = nuevo;
      _firmaGuardada = f;
      // Lo de la tienda que falta por contar, con la cuenta del servidor (12 nov 2026: sin eso no se termina). Un servidor
      // de antes no lo manda: se sigue con la cuenta de aquí.
      final pc = r['por_contar'];
      if (pc is Map) deLaTienda = aInt(pc['mas']) + aInt(pc['menos']);
      if (soporte) _soporte = aTexto(r['soporte']);
      final h = DateTime.now();
      horaGuardado = '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';
      if (sinNumero && id != null) {
        // Nació: lo del teléfono pasa a su número.
        await _borrarBorrador(null);
        if (difiere) await _escribirBorrador();
      }
      if (!difiere) await _borrarBorrador(id);
      ok = true;
    } on ApiError catch (e) {
      errorGuardar = e;
      _trasFallo(e);
    }
    _enCurso = null;
    completo.complete(ok);
    if (etapa == EtapaContar.contando && ok && (_otraVez || sucio)) _programar(400);
    _otraVez = false;
    _avisar();
    return ok;
  }

  /// Sin red o con el servidor caído se vuelve a intentar solo, cada vez más espaciado; lo demás se dice y espera.
  void _trasFallo(ApiError e) {
    if (e.status == 423) {
      _bloquear(e.mensaje);
      return;
    }
    if (e.sinRed || e.status >= 500) {
      _fallos++;
      _reintento?.cancel();
      const esperas = [3, 6, 12, 20, 30];
      _reintento = Timer(Duration(seconds: esperas[min(_fallos - 1, esperas.length - 1)]), () {
        if (sucio && _enCurso == null) guardarYa();
      });
      return;
    }
    if (RegExp(r'no se encontr[oó] el conteo', caseSensitive: false).hasMatch(e.mensaje)) _cerrar(e.mensaje);
  }

  /// Reintentar ya (el botón de la banda).
  Future<bool> reintentar() {
    _fallos = 0;
    _reintento?.cancel();
    return guardarYa();
  }

  /// Hasta que lo del teléfono y lo del sistema sean lo mismo (con cambios hechos mientras se guardaba, otra vuelta).
  Future<bool> guardarTodo([int vueltas = 0]) async {
    final ok = await guardarYa();
    if (!ok) return false;
    if (sucio && vueltas < 4) return guardarTodo(vueltas + 1);
    return !sucio;
  }

  /// Antes de salir: guarda lo que falte. False si no se pudo (lo contado queda en el teléfono).
  Future<bool> antesDeSalir() async {
    if (!sucio) return true;
    await _escribirBorrador();
    return guardarTodo();
  }

  // ── Terminar ────────────────────────────────────────────────────

  /// Lo que pide terminar, el texto de la web.
  static const textoAntesDeTerminar =
      'Antes de terminar, que nada quede sin cantidad (0 si no hay ninguno), que todo tenga su foto y que esté contado todo lo de la tienda.';

  /// Lo que dice el aviso tras «Guardar borrador», por lo que contestó el servidor (`textoDelSoporte` de la web).
  static String textoDelSoporte(String soporte) => switch (soporte) {
        'enviado' => 'Borrador guardado y enviado al grupo.',
        'reciente' => 'Borrador guardado. Su soporte ya salió al grupo hace menos de un minuto.',
        'sin_grupo' => 'Borrador guardado. Ninguna regla manda este soporte a un grupo del chat.',
        _ => 'Borrador guardado.',
      };

  /// «💾 Guardar borrador» (12 nov 2026, como la captura de la web): primero lo pendiente, como siempre ([guardarTodo]), y
  /// después lo que hay con la marca `soporte`, aunque no quedara nada pendiente. El servidor publica el soporte en el grupo
  /// del conteo (uno por minuto como mucho) y dice qué pasó; el autoguardado nunca lo manda. Devuelve el aviso (vacío si la
  /// pantalla cambió de etapa: cerrado o bloqueado) y si salió mal.
  Future<({String texto, bool mal})> guardarBorrador() async {
    if (etapa != EtapaContar.contando || lineas.isEmpty || ubicacion == null || enviandoBorrador) return (texto: '', mal: false);
    if (borrador != null) {
      return (texto: 'Primero decide qué hacer con los cambios de este teléfono: recupéralos o descártalos.', mal: true);
    }
    enviandoBorrador = true;
    _avisar();
    try {
      var ok = await guardarTodo();
      if (etapa != EtapaContar.contando) return (texto: '', mal: false);
      if (ok) {
        _soporte = '';
        ok = await _guardar(soporte: true);
        if (etapa != EtapaContar.contando) return (texto: '', mal: false);
      }
      if (!ok || id == null) {
        final e = errorGuardar;
        return (
          texto: 'No se pudo guardar el borrador: ${e == null ? 'inténtalo de nuevo.' : (e.sinRed ? 'no hay conexión.' : e.mensaje)} Lo contado sigue en este teléfono.',
          mal: true,
        );
      }
      return (texto: textoDelSoporte(_soporte), mal: false);
    } finally {
      enviandoBorrador = false;
      _avisar();
    }
  }

  /// Termina el conteo: primero se guarda TODO y después el paso de Mi panel (`accion` = 'finalizar', que vuelve a mirar
  /// lo que está en blanco y la foto). Devuelve por qué no se pudo, o null (terminado, o la pantalla cambió de etapa).
  Future<String?> terminar() async {
    if (terminando || etapa != EtapaContar.contando) return null;
    if (sinContar.isNotEmpty || sinFoto.isNotEmpty) return textoAntesDeTerminar;
    terminando = true;
    _avisar();
    final ok = await guardarTodo();
    if (etapa != EtapaContar.contando) {
      terminando = false;
      _avisar();
      return null;
    }
    final numero = id;
    if (!ok || numero == null) {
      terminando = false;
      _avisar();
      final e = errorGuardar;
      return 'No se pudo guardar el conteo: ${e == null ? 'inténtalo de nuevo.' : (e.sinRed ? 'no hay conexión.' : e.mensaje)} Lo contado sigue en este teléfono; vuelve a intentarlo.';
    }
    try {
      final r = exigirExito(await api.post('/mi-panel/conteos/$numero/accion', {'accion': 'finalizar', 'nota': ''}));
      resumenFin = resumen();
      msgFin = aTexto(r['msg']).isEmpty ? 'Conteo terminado.' : aTexto(r['msg']);
      etapa = EtapaContar.terminado;
      terminando = false;
      _timer?.cancel();
      _reintento?.cancel();
      await _borrarBorrador(numero);
      await _borrarBorrador(null);
      _avisar();
      return null;
    } on ApiError catch (e) {
      terminando = false;
      _avisar();
      if (e.status == 423) {
        _bloquear(e.mensaje);
        return null;
      }
      if (e.status == 404) {
        _cerrar('El conteo #$numero ya no está abierto: puede que se haya terminado en otro sitio.');
        return null;
      }
      return e.sinRed ? 'No hay conexión: el conteo quedó guardado, pero no se pudo terminar. Vuelve a intentarlo.' : e.mensaje;
    }
  }

  void _bloquear(String msg) {
    if (etapa != EtapaContar.contando && etapa != EtapaContar.tienda) return;
    unawaited(_escribirBorrador());
    msgBloqueo = msg;
    etapa = EtapaContar.bloqueado;
    _timer?.cancel();
    _reintento?.cancel();
    _avisar();
  }

  void _cerrar(String msg) {
    if (etapa == EtapaContar.cerrado) return;
    msgCerrado = msg;
    etapa = EtapaContar.cerrado;
    _timer?.cancel();
    _reintento?.cancel();
    unawaited(_borrarBorrador(id));
    _avisar();
  }

  // ── Lo que queda en el teléfono ─────────────────────────────────

  String _clave(int? numero) => 'u${miId}_conteo_${numero == null ? 'nuevo' : 'c$numero'}';

  static List<LineaConteo> _lineasDe(Map<String, dynamic> b) => [for (final l in aListaDeMapas(b['lineas'])) LineaConteo.deBorrador(l)];

  Future<Map<String, dynamic>?> _leerBorrador(int? numero) async {
    try {
      final s = await local.leer(_clave(numero));
      if (s == null || s.isEmpty) return null;
      final g = jsonDecode(s);
      if (g is Map<String, dynamic> && aInt(g['v']) == 1 && aListaDeMapas(g['lineas']).isNotEmpty && aMapa(g['ubicacion']).isNotEmpty) {
        final t = DateTime.fromMillisecondsSinceEpoch(aInt(g['t']));
        if (DateTime.now().difference(t) < const Duration(days: 14)) return g;
      }
      await _borrarBorrador(numero);
    } catch (_) {
      // Un borrador roto no se ofrece.
    }
    return null;
  }

  void _programarBorrador() {
    _tBorrador?.cancel();
    _tBorrador = Timer(const Duration(milliseconds: 300), () => unawaited(_escribirBorrador()));
  }

  Future<void> _escribirBorrador() async {
    _tBorrador?.cancel();
    // Con uno por decidir no se escribe: su clave es la misma y lo pisaría con lo de ahora.
    if (borrador != null || ubicacion == null || !difiere) return;
    if (etapa != EtapaContar.contando && etapa != EtapaContar.bloqueado) return;
    await local.guardar(_clave(id), jsonEncode({
      'v': 1,
      't': DateTime.now().millisecondsSinceEpoch,
      'id': id,
      'marca': id == null ? marca : '',
      'ubicacion': ubicacion,
      'notas': notas,
      'lineas': [for (final l in lineas) l.aBorrador()],
    }));
  }

  Future<void> _borrarBorrador(int? numero) async {
    // `AlmacenLocal` no tiene «borrar una»: se deja vacía, que al leer no se ofrece.
    await local.guardar(_clave(numero), '');
  }

  /// Recupera lo del teléfono: reemplaza lo que tenga el sistema (se guarda enseguida).
  void recuperarBorrador() {
    final g = borrador;
    if (g == null) return;
    borrador = null;
    if (id == null) {
      ubicacion = Map<String, dynamic>.from(aMapa(g['ubicacion']));
      marca = aTexto(g['marca']).isNotEmpty ? aTexto(g['marca']) : _nuevaMarca();
    }
    notas = aTexto(g['notas']);
    lineas = _lineasDe(g);
    etapa = EtapaContar.contando;
    _programar(200);
  }

  void descartarBorrador() {
    if (borrador == null) return;
    borrador = null;
    unawaited(_borrarBorrador(id));
    _avisar();
  }

  /// La marca de un conteo nuevo mientras no tiene número (`client_token`, `[A-Za-z0-9-]{16,64}`).
  static String _nuevaMarca() {
    final r = Random.secure();
    return List<String>.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
  }
}
