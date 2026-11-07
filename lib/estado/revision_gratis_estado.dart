import 'dart:math';

import '../modelos/util.dart';

// «Revisión gratis» (app 0.9.22, 5 nov 2026): lo que el mecánico va llenando, como `S.r` de `chat/revision_gratis.blade.php`.
// Va aparte de las pantallas para que el borrador, las reglas y lo que se manda se puedan probar sin ellas. El servidor repite
// las reglas (`App\RevisionGratis\Registro`): estas solo evitan un viaje.

const estadoBien = 'bien';
const estadoAtencion = 'atencion';
const estadoCambiar = 'cambiar';

// ── La cédula (7 nov 2026: teclado propio, como la web) ──
// El servidor la compara solo en dígitos y sin ceros delante (`App\RevisionGratis\Cedula`): la letra no cuenta.

const cedulaMinima = 5;
const cedulaMaxima = 10;

/// Solo los dígitos, sin ceros delante y hasta [cedulaMaxima]: «V-27.941.664» queda en 27941664.
String limpiarCedula(String texto) {
  final d = texto.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
  return d.length > cedulaMaxima ? d.substring(0, cedulaMaxima) : d;
}

/// Lo pegado: un RIF de persona («V-27941664-0») trae al final su dígito verificador, que el cliente no se sabe, y se quita
/// como hace `Cedula::deFicha`.
String cedulaPegada(String texto) {
  final t = texto.trim();
  final rif = RegExp(r'^(.*\d)\s*-\s*\d$').firstMatch(t);
  final base = rif != null && RegExp(r'^[A-Za-z]').hasMatch(t) ? rif.group(1)! : t;
  return limpiarCedula(base);
}

/// Una tecla del teclado: un dígito se suma (sin cero delante y hasta el tope); `borrar` quita el último.
String conTecla(String actual, String tecla) {
  if (tecla == 'borrar') return actual.isEmpty ? actual : actual.substring(0, actual.length - 1);
  if (!RegExp(r'^\d$').hasMatch(tecla) || actual.length >= cedulaMaxima || (actual.isEmpty && tecla == '0')) return actual;
  return actual + tecla;
}

/// 27941664 → «27.941.664».
String cedulaLegible(String cedula) => cedula.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// Las referencias del filtro si el servidor no las manda (`Puntos::FILTROS`, 7 nov 2026).
const clavesDeFiltro = ['MILLARD', 'WIX', 'WEB'];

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
        ubicaciones = aListaDeMapas(j['ubicaciones']),
        filtros = aListaDeMapas(j['filtros']),
        puedePlantilla = aBool(j['puede_plantilla']),
        plantillas = aListaDeMapas(j['plantillas']);

  /// Las de siempre: las de una tienda que no tocó su plantilla (y las de un servidor de antes del 6 nov 2026).
  final List<Map<String, dynamic>> zonas;
  final List<String> aceites;
  final List<String> viscosidades;
  final List<String> tipos;
  final List<String> marcasCarro;
  final List<int> proximosKm;
  final List<int> proximosMeses;
  final List<Map<String, dynamic>> ubicaciones;

  /// Las referencias del filtro (`{clave, nombre, ejemplo}`: Millard, Wix, Web).
  final List<Map<String, dynamic>> filtros;

  /// Puede cambiar las preguntas de sus tiendas (`revision_gratis.plantilla`).
  final bool puedePlantilla;

  /// Las preguntas de cada tienda (`Plantilla::deTiendas`: `{location_id, propia, zonas}`). Cambian al guardar el editor.
  List<Map<String, dynamic>> plantillas;

  static List<String> _textos(dynamic v) => v is List ? v.map(aTexto).toList() : const [];
  static List<int> _enteros(dynamic v) => v is List ? v.map(aInt).toList() : const [];

  List<String> get clavesFiltro => filtros.isEmpty ? clavesDeFiltro : [for (final f in filtros) aTexto(f['clave']).toUpperCase()];

  /// Las preguntas de esa tienda: las suyas si tiene, o las de siempre (6 nov 2026, `usarPlantilla` de la web).
  List<Map<String, dynamic>> zonasDe(int tienda) {
    final p = plantillas.where((x) => aInt(x['location_id']) == tienda).firstOrNull;
    final propias = p == null ? const <Map<String, dynamic>>[] : aListaDeMapas(p['zonas']).where((z) => aListaDeMapas(z['puntos']).isNotEmpty).toList();
    return propias.isNotEmpty ? propias : zonas;
  }

  /// Clave y título de las preguntas de esa tienda, en orden.
  Map<String, String> titulosDe(int tienda) => {
        for (final z in zonasDe(tienda))
          for (final p in aListaDeMapas(z['puntos'])) aTexto(p['clave']): aTexto(p['titulo']),
      };

  /// Clave y título de las de siempre.
  Map<String, String> get titulos => titulosDe(0);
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

  /// El tipo escrito a mano («Otro», 7 nov 2026): hasta 20 letras.
  bool aceiteTipoOtro = false;
  int potes = 4;

  /// El filtro por su referencia (7 nov 2026): `MILLARD`, `WIX`, `WEB`, `OTRA` o vacío (sin filtro), y el número.
  String filtroRef = '';
  String filtroNum = '';
  int proximoKm = 0;
  String proximaFecha = '';
  String observaciones = '';
  int locationId = 0;
  final puntos = <String, PuntoMarcado>{};

  List<String> get pasos => cambio ? const ['km', 'aceite', 'puntos', 'proximo', 'revisar'] : const ['km', 'puntos', 'revisar'];

  int? get kmEntero => int.tryParse(km.trim());

  /// Siempre en potes (Marcos, 5 nov 2026): se quitaron el galón y el tambor.
  String get cantidadTexto => '$potes ${potes == 1 ? 'pote' : 'potes'}';

  /// El filtro como se guarda: «WIX 51060», o lo escrito si es de otra referencia (`filtroTxt` de la web).
  String get filtroTexto {
    final n = filtroNum.trim().toUpperCase();
    if (filtroRef.isEmpty) return '';
    return filtroRef == 'OTRA' ? n : (n.isEmpty ? filtroRef : '$filtroRef $n');
  }

  /// Lo contrario: «WIX 51060» elige Wix y deja 51060; lo que no empiece por una referencia va a «Otra».
  void partirFiltro(String texto, List<String> claves) {
    final t = texto.trim().toUpperCase();
    final ref = claves.where((c) => t == c || t.startsWith('$c ')).firstOrNull;
    filtroRef = t.isEmpty ? '' : (ref ?? 'OTRA');
    filtroNum = ref == null ? t : t.substring(ref.length).trim();
  }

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
  void igualQue(Map<String, dynamic> cambioAnterior, List<String> aceites, {List<String> tipos = const [], List<String> filtros = clavesDeFiltro}) {
    aceiteMarca = aTexto(cambioAnterior['aceite_marca']);
    aceiteOtra = aceiteMarca.isNotEmpty && !aceites.contains(aceiteMarca);
    aceiteViscosidad = aTexto(cambioAnterior['aceite_viscosidad']);
    aceiteTipo = aTexto(cambioAnterior['aceite_tipo']);
    aceiteTipoOtro = aceiteTipo.isNotEmpty && tipos.isNotEmpty && !tipos.contains(aceiteTipo);
    partirFiltro(aTexto(cambioAnterior['filtro']), filtros);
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
        if (aceiteMarca.trim().isEmpty || aceiteViscosidad.isEmpty || aceiteTipo.trim().isEmpty) return 'Completa el aceite: marca, viscosidad y tipo.';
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
        'aceite_tipo': aceiteTipo.trim(),
        'aceite_cantidad': cantidadTexto,
        'filtro': filtroTexto,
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
        'aceite_tipo_otro': aceiteTipoOtro,
        'potes': potes,
        'filtro_ref': filtroRef,
        'filtro_num': filtroNum,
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
      ..aceiteTipoOtro = aBool(j['aceite_tipo_otro'])
      ..potes = aInt(j['potes']).clamp(1, 30)
      ..proximoKm = aInt(j['proximo_km'])
      ..proximaFecha = aTexto(j['proxima_fecha'])
      ..observaciones = aTexto(j['observaciones'])
      ..locationId = aInt(j['location_id']);
    // Un borrador de antes del 7 nov 2026 traía el filtro entero.
    if (j.containsKey('filtro_ref')) {
      r
        ..filtroRef = aTexto(j['filtro_ref'])
        ..filtroNum = aTexto(j['filtro_num']);
    } else {
      r.partirFiltro(aTexto(j['filtro']), clavesDeFiltro);
    }
    for (final e in aMapa(j['puntos']).entries) {
      r.puntos[e.key] = PuntoMarcado.desde(aMapa(e.value));
    }
    return r;
  }
}
