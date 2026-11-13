import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/util.dart';

// «📷 Reconocer» del conteo (app 0.9.37, 12 nov 2026), como `public/js/conteo_reconocer.js` de la web: las huellas de las
// fotos de los productos de la tienda (las calcula el servidor una vez por foto, `App\Productos\HuellasDeFotos`), la de la
// cámara (`motor_huellas.dart`) y la comparación, que es nativa: el coseno, el mejor entre los 3 recortes del cuadro y las
// 3 fotos de cada producto, y los 3 más parecidos para que la persona elija.

/// El extractor y la receta (`HuellasDeFotos::MODELO`, `VERSION` y `DIM`). Una huella de otro modelo o de otra receta no se
/// compara con estas: si el servidor cambia, esta app dice que hay que actualizarla.
const modeloHuellas = 'mobilenet_v3_small_100_224';
const versionHuellas = 1;
const dimHuellas = 1024;

/// Los recortes del cuadro (`escalas` de la web): el entero, el 80 % y el 64 % del centro.
const escalasReconocer = <double>[1, 0.8, 0.64];

/// Por debajo, «No lo reconozco»; entre los dos, salen con el aviso de mirar la etiqueta (`umbral` de la web).
const umbralNada = 0.45;
const umbralPoco = 0.6;

/// El vector con largo 1 (`normalizar` de la web).
Float32List normalizarHuella(List<double> v) {
  var s = 0.0;
  for (final x in v) {
    s += x * x;
  }
  final n = s > 0 ? math.sqrt(s) : 1.0;
  final o = Float32List(v.length);
  for (var i = 0; i < v.length; i++) {
    o[i] = v[i] / n;
  }
  return o;
}

/// Una huella como la guarda el servidor (base64 de 1.024 bytes en int8), normalizada (`deTexto` de la web). Null si no
/// tiene el largo del modelo.
Float32List? huellaDeTexto(String texto) {
  final List<int> b;
  try {
    b = base64Decode(texto);
  } catch (_) {
    return null;
  }
  if (b.length != dimHuellas) return null;
  return normalizarHuella([for (final c in b) (c > 127 ? c - 256 : c).toDouble()]);
}

/// Una huella de la cámara tal como la manda la página del motor: los 1.024 números en float32, en base64.
Float32List? huellaDeFloat32(String texto) {
  final Uint8List b;
  try {
    b = base64Decode(texto);
  } catch (_) {
    return null;
  }
  if (b.length != dimHuellas * 4) return null;
  // Una copia: la vista sobre los bytes tiene que empezar alineada a 4.
  return Float32List.fromList(Float32List.view(Uint8List.fromList(b).buffer));
}

/// El parecido de dos huellas normalizadas: el coseno (`parecido` de la web).
double parecidoHuellas(Float32List a, Float32List b) {
  var s = 0.0;
  final n = math.min(a.length, b.length);
  for (var i = 0; i < n; i++) {
    s += a[i] * b[i];
  }
  return s;
}

/// Un producto de la tienda con sus huellas, como lo manda `HuellasDeFotos::deLaTienda`.
class ProductoReconocible {
  const ProductoReconocible({
    required this.id,
    required this.variaciones,
    required this.nombre,
    required this.sku,
    required this.marca,
    required this.foto,
    required this.huellas,
  });

  factory ProductoReconocible.deJson(Map<String, dynamic> p) => ProductoReconocible(
        id: aInt(p['id']),
        variaciones: [for (final v in (p['variaciones'] is List ? p['variaciones'] as List : const [])) aInt(v)],
        nombre: aTexto(p['nombre']),
        sku: aTexto(p['sku']),
        marca: aTexto(p['marca']),
        foto: aTexto(p['foto']),
        huellas: [
          for (final h in (p['huellas'] is List ? p['huellas'] as List : const []))
            if (huellaDeTexto(aTexto(h)) case final v?) v,
        ],
      );

  final int id;
  final List<int> variaciones;
  final String nombre;
  final String sku;
  final String marca;

  /// La miniatura de la foto de frente, relativa (`/uploads/productos_fotos/mini/…`); vacía si no hay.
  final String foto;
  final List<Float32List> huellas;
}

/// Un candidato: el producto y su mejor parecido.
typedef CandidatoReconocido = ({ProductoReconocible p, double s});

/// Los [n] productos más parecidos a la foto (`rankear` de la web): el parecido de cada uno es el mejor entre sus fotos y
/// los recortes de la cámara ([consultas]).
List<CandidatoReconocido> rankearHuellas(List<Float32List> consultas, List<ProductoReconocible> lista, {int n = 3}) {
  final out = <CandidatoReconocido>[];
  for (final p in lista) {
    var mejor = -2.0;
    for (final v in p.huellas) {
      for (final q in consultas) {
        final s = parecidoHuellas(q, v);
        if (s > mejor) mejor = s;
      }
    }
    if (p.huellas.isNotEmpty) out.add((p: p, s: mejor));
  }
  out.sort((a, b) => b.s.compareTo(a.s));
  return out.take(n).toList();
}

/// Lo que hay para reconocer en una tienda: los productos, y si salió de lo guardado en el teléfono porque el sistema no
/// respondió ([sinRed]).
class DatosDeReconocer {
  const DatosDeReconocer({required this.productos, this.sinRed = false});

  final List<ProductoReconocible> productos;
  final bool sinRed;
}

/// El sistema reconoce con otro modelo o con otra receta: hay que actualizar la app.
class OtroModeloDeHuellas implements Exception {
  const OtroModeloDeHuellas();

  @override
  String toString() => 'El reconocimiento del sistema cambió: actualiza la app para reconocer productos.';
}

/// Las huellas de los productos de una tienda (`GET mi-panel/conteos/reconocer`), guardadas en el teléfono por tienda,
/// modelo y receta (la web las guarda en IndexedDB): la vez siguiente se pide solo lo que cambió (`desde`, el `hasta` de
/// la anterior), y sin señal se reconoce con lo guardado. `ids` llega siempre entero: lo que no esté, se quita.
class HuellasDeTienda {
  HuellasDeTienda({required this.api, AlmacenLocal? local, this.miId = 0}) : local = local ?? AlmacenEnMemoria();

  final Api api;
  final AlmacenLocal local;
  final int miId;

  /// Lo ya leído en esta sesión: dos minutos sin volver a pedirlo (como la web).
  static final Map<String, ({DateTime t, List<ProductoReconocible> lista})> _memoria = {};

  /// Para las pruebas: se olvida lo leído.
  static void olvidar() => _memoria.clear();

  String _clave(int ubicacion) => 'u${miId}_huellas_${modeloHuellas}_v${versionHuellas}_t$ubicacion';

  /// Lo guardado en el teléfono de esa tienda, sin pedir nada (para reconocer mientras llega lo nuevo).
  Future<List<ProductoReconocible>> guardadas(int ubicacion) async {
    final g = await _leer(ubicacion);
    return g == null ? const [] : _armar(aMapa(g['mapa']));
  }

  /// Las de la tienda: lo guardado puesto al día con el sistema. Con [conteo], las de su tienda (el conteo que se cuenta);
  /// sin él, las de [ubicacion] (uno nuevo, antes de guardarse). Sin señal y con algo guardado, eso, con [DatosDeReconocer.sinRed].
  Future<DatosDeReconocer> cargar({int? conteo, required int ubicacion, bool forzar = false}) async {
    final clave = _clave(ubicacion);
    final m = _memoria[clave];
    if (!forzar && m != null && DateTime.now().difference(m.t) < const Duration(minutes: 2)) {
      return DatosDeReconocer(productos: m.lista);
    }
    final guardado = await _leer(ubicacion);
    final mapa = <String, dynamic>{...aMapa(guardado?['mapa'])};
    final hasta = aTexto(guardado?['hasta']);
    final Map<String, dynamic> r;
    try {
      r = exigirExito(await api.get('/mi-panel/conteos/reconocer', query: {
        if (conteo != null) 'conteo': '$conteo' else 'ubicacion': '$ubicacion',
        if (hasta.isNotEmpty) 'desde': hasta,
      }));
    } on ApiError catch (e) {
      final lista = _armar(mapa);
      // Sin señal (o el sistema no respondió): se sigue con lo guardado en el teléfono, si hay.
      if ((e.sinRed || e.status >= 500) && lista.isNotEmpty) return DatosDeReconocer(productos: lista, sinRed: true);
      rethrow;
    }
    if (aTexto(r['modelo']) != modeloHuellas || aInt(r['version']) != versionHuellas) throw const OtroModeloDeHuellas();
    final nuevo = r['completo'] == true ? <String, dynamic>{} : mapa;
    for (final p in aListaDeMapas(r['productos'])) {
      nuevo['${aInt(p['id'])}'] = p;
    }
    if (r['ids'] is List) {
      final vale = {for (final i in r['ids'] as List) '${aInt(i)}'};
      nuevo.removeWhere((k, _) => !vale.contains(k));
    }
    await local.guardar(clave, jsonEncode({'v': 1, 'hasta': r['hasta'], 't': DateTime.now().millisecondsSinceEpoch, 'mapa': nuevo}));
    final lista = _armar(nuevo);
    _memoria[clave] = (t: DateTime.now(), lista: lista);
    return DatosDeReconocer(productos: lista);
  }

  Future<Map<String, dynamic>?> _leer(int ubicacion) async {
    try {
      final s = await local.leer(_clave(ubicacion));
      if (s == null || s.isEmpty) return null;
      final g = jsonDecode(s);
      return g is Map<String, dynamic> && aInt(g['v']) == 1 ? g : null;
    } catch (_) {
      return null;
    }
  }

  static List<ProductoReconocible> _armar(Map<String, dynamic> mapa) => [
        for (final p in mapa.values)
          if (p is Map<String, dynamic>) ProductoReconocible.deJson(p),
      ].where((p) => p.huellas.isNotEmpty).toList();
}
