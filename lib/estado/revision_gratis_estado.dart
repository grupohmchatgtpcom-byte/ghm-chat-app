import 'dart:math';

import '../modelos/util.dart';

// «Revisión gratis» (app 0.9.22, 5 nov 2026): lo que el mecánico va llenando, como `S.r` de `chat/revision_gratis.blade.php`.
// Va aparte de las pantallas para que el borrador, las reglas y lo que se manda se puedan probar sin ellas. El servidor repite
// las reglas (`App\RevisionGratis\Registro`): estas solo evitan un viaje.

const estadoBien = 'bien';
const estadoAtencion = 'atencion';
const estadoCambiar = 'cambiar';

/// Lo que se elige en la revisión, del inicio de la herramienta (`Puntos::paraLaHerramienta`).
class CatalogoRevision {
  CatalogoRevision(Map<String, dynamic> j)
      : zonas = aListaDeMapas(j['zonas']),
        aceites = _textos(j['aceites']),
        viscosidades = _textos(j['viscosidades']),
        tipos = _textos(j['tipos']),
        marcasCarro = _textos(j['marcas_carro']),
        proximosKm = _enteros(j['proximos_km']),
        proximosMeses = _enteros(j['proximos_meses']),
        ubicaciones = aListaDeMapas(j['ubicaciones']);

  final List<Map<String, dynamic>> zonas;
  final List<String> aceites;
  final List<String> viscosidades;
  final List<String> tipos;
  final List<String> marcasCarro;
  final List<int> proximosKm;
  final List<int> proximosMeses;
  final List<Map<String, dynamic>> ubicaciones;

  static List<String> _textos(dynamic v) => v is List ? v.map(aTexto).toList() : const [];
  static List<int> _enteros(dynamic v) => v is List ? v.map(aInt).toList() : const [];

  /// Clave y título de los 14, en orden.
  Map<String, String> get titulos => {
        for (final z in zonas)
          for (final p in aListaDeMapas(z['puntos'])) aTexto(p['clave']): aTexto(p['titulo']),
      };
}

/// Un punto marcado. La foto se sube al tomarla: lo que viaja al guardar es su referencia.
class PuntoMarcado {
  PuntoMarcado({required this.estado, this.nota = '', this.ref = '', this.url = ''});

  String estado;
  String nota;
  String ref;
  String url;
  bool subiendo = false;

  bool get pideFoto => estado != estadoBien;

  Map<String, dynamic> aBorrador() => {'estado': estado, 'nota': nota, 'ref': ref, 'url': url};

  factory PuntoMarcado.desde(Map<String, dynamic> j) =>
      PuntoMarcado(estado: aTexto(j['estado']), nota: aTexto(j['nota']), ref: aTexto(j['ref']), url: aTexto(j['url']));
}

/// El `token` de la revisión: uno solo aunque se reintente, para que el servidor devuelva la misma visita.
String tokenDeRevision([Random? azar]) {
  final r = azar ?? Random.secure();
  return List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
}

String fechaIso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// `meses` después de `hoy`, sin pasarse de fin de mes: del 31 de enero sale el 28 de febrero.
String sumarMeses(DateTime hoy, int meses) {
  final ultimo = DateTime(hoy.year, hoy.month + meses + 1, 0).day;
  return fechaIso(DateTime(hoy.year, hoy.month + meses, min(hoy.day, ultimo)));
}

String milesKm(int n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

class RevisionNueva {
  RevisionNueva({required this.vehiculoId, String? token}) : token = token ?? tokenDeRevision();

  final String token;
  final int vehiculoId;
  bool cambio = true;
  String km = '';
  bool noMarca = false;
  String aceiteMarca = '';
  bool aceiteOtra = false;
  String aceiteViscosidad = '';
  String aceiteTipo = '';
  int potes = 4;
  String filtro = '';
  int proximoKm = 0;
  String proximaFecha = '';
  String observaciones = '';
  int locationId = 0;
  final puntos = <String, PuntoMarcado>{};

  List<String> get pasos => cambio ? const ['km', 'aceite', 'puntos', 'proximo', 'revisar'] : const ['km', 'puntos', 'revisar'];

  int? get kmEntero => int.tryParse(km.trim());

  /// Siempre en potes (Marcos, 5 nov 2026): se quitaron el galón y el tambor.
  String get cantidadTexto => '$potes ${potes == 1 ? 'pote' : 'potes'}';

  bool get subiendoFotos => puntos.values.any((p) => p.subiendo);

  int cuenta(String estado) => puntos.values.where((p) => p.estado == estado).length;

  /// Tocar el mismo estado lo quita: un punto sin marcar es «no se revisó».
  void marcar(String clave, String estado) {
    final p = puntos[clave];
    if (p == null) {
      puntos[clave] = PuntoMarcado(estado: estado);
    } else if (p.estado == estado) {
      puntos.remove(clave);
    } else {
      p.estado = estado;
    }
  }

  void todoBien(Iterable<String> claves) {
    for (final c in claves) {
      puntos.putIfAbsent(c, () => PuntoMarcado(estado: estadoBien));
    }
  }

  /// El aceite del último cambio del carro (`cambio` de `Ficha::vehiculo`).
  void igualQue(Map<String, dynamic> cambioAnterior, List<String> aceites) {
    aceiteMarca = aTexto(cambioAnterior['aceite_marca']);
    aceiteOtra = aceiteMarca.isNotEmpty && !aceites.contains(aceiteMarca);
    aceiteViscosidad = aTexto(cambioAnterior['aceite_viscosidad']);
    aceiteTipo = aTexto(cambioAnterior['aceite_tipo']);
    filtro = aTexto(cambioAnterior['filtro']);
    final n = RegExp(r'^(\d+)').firstMatch(aTexto(cambioAnterior['aceite_cantidad']));
    if (n != null) potes = int.parse(n.group(1)!).clamp(1, 30);
  }

  /// Lo más común en las tiendas: +5.000 km y +2 meses.
  void proponerProximo(DateTime hoy) {
    final k = kmEntero;
    if (!noMarca && k != null && proximoKm <= k) proximoKm = k + 5000;
    if (proximaFecha.isEmpty) proximaFecha = sumarMeses(hoy, 2);
  }

  /// Lo que falta para pasar de un paso, en las palabras del servidor. Null: se puede seguir.
  String? faltaEn(String paso, {required DateTime hoy, required Map<String, String> titulos}) {
    switch (paso) {
      case 'km':
        if (!noMarca && (kmEntero == null || kmEntero! < 0)) return 'Escribe el kilometraje, o marca «No marca».';
      case 'aceite':
        if (aceiteMarca.trim().isEmpty || aceiteViscosidad.isEmpty || aceiteTipo.isEmpty) return 'Completa el aceite: marca, viscosidad y tipo.';
      case 'puntos':
        if (subiendoFotos) return 'Espera a que terminen de subir las fotos.';
        if (!cambio && puntos.isEmpty) return 'Marca al menos un punto de la revisión.';
        for (final e in puntos.entries) {
          if (e.value.pideFoto && e.value.ref.isEmpty) return 'Falta la foto de «${titulos[e.key] ?? e.key}»: en Atención o Cambiar es obligatoria.';
        }
      case 'proximo':
        final k = kmEntero;
        if (!noMarca && k != null && proximoKm <= k) return 'El próximo kilometraje tiene que ser mayor que el de hoy.';
        if (proximaFecha.compareTo(fechaIso(hoy)) <= 0) return 'La fecha del próximo cambio tiene que ser después de hoy.';
      case 'revisar':
        if (locationId == 0) return 'Elige la tienda donde se hizo la revisión.';
    }
    return null;
  }

  /// El cuerpo de `revision-gratis/visita`, como `guardarVisita` de la web. Un punto sin marcar no se manda.
  Map<String, dynamic> aEnvio() => {
        'token': token,
        'vehiculo_id': vehiculoId,
        'location_id': locationId,
        'cambio_aceite': cambio,
        'no_marca': noMarca,
        'kilometraje': noMarca ? '' : km.trim(),
        'aceite_marca': aceiteMarca.trim(),
        'aceite_viscosidad': aceiteViscosidad,
        'aceite_tipo': aceiteTipo,
        'aceite_cantidad': cantidadTexto,
        'filtro': filtro.trim(),
        'proximo_km': noMarca ? '' : proximoKm,
        'proxima_fecha': proximaFecha,
        'observaciones': observaciones.trim(),
        'puntos': {
          for (final e in puntos.entries) e.key: {'estado': e.value.estado, 'nota': e.value.nota.trim(), 'foto': e.value.ref.isEmpty ? null : e.value.ref},
        },
      };

  Map<String, dynamic> aBorrador() => {
        'token': token,
        'vehiculo_id': vehiculoId,
        'cambio': cambio,
        'km': km,
        'no_marca': noMarca,
        'aceite_marca': aceiteMarca,
        'aceite_otra': aceiteOtra,
        'aceite_viscosidad': aceiteViscosidad,
        'aceite_tipo': aceiteTipo,
        'potes': potes,
        'filtro': filtro,
        'proximo_km': proximoKm,
        'proxima_fecha': proximaFecha,
        'observaciones': observaciones,
        'location_id': locationId,
        'puntos': {for (final e in puntos.entries) e.key: e.value.aBorrador()},
      };

  factory RevisionNueva.desdeBorrador(Map<String, dynamic> j) {
    final r = RevisionNueva(vehiculoId: aInt(j['vehiculo_id']), token: aTexto(j['token']))
      ..cambio = aBool(j['cambio'])
      ..km = aTexto(j['km'])
      ..noMarca = aBool(j['no_marca'])
      ..aceiteMarca = aTexto(j['aceite_marca'])
      ..aceiteOtra = aBool(j['aceite_otra'])
      ..aceiteViscosidad = aTexto(j['aceite_viscosidad'])
      ..aceiteTipo = aTexto(j['aceite_tipo'])
      ..potes = aInt(j['potes']).clamp(1, 30)
      ..filtro = aTexto(j['filtro'])
      ..proximoKm = aInt(j['proximo_km'])
      ..proximaFecha = aTexto(j['proxima_fecha'])
      ..observaciones = aTexto(j['observaciones'])
      ..locationId = aInt(j['location_id']);
    for (final e in aMapa(j['puntos']).entries) {
      r.puntos[e.key] = PuntoMarcado.desde(aMapa(e.value));
    }
    return r;
  }
}
