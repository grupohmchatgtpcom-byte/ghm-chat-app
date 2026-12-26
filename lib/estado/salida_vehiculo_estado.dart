import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/vistas_del_carro.dart' show angulosDe;
import 'checkin_equipos_estado.dart' show sinAcentos;
import 'lavado_vehiculo_estado.dart' show errorDeEnvio, errorDeInicio, fotoDeVista;

// «Marcar salida», del ⊞ (app 0.9.43, 18 nov 2026), la herramienta del chat web (`chat/salida_vehiculo`): cada vez que un
// carro sale, quien lo saca elige el carro, escribe a dónde va (los destinos más usados, a un toque) y toma sus 4 fotos
// —las mismas vistas del lavado—. Solo la salida: ni el regreso ni el kilometraje se marcan (decisión del usuario; no
// añadirlos aquí). Guarda con `SalidaVehiculoController::guardar` → `App\Vehiculos\Diario\Salida::registrar` por
// `salida-vehiculo` con el token, y la ficha sale en este chat si tiene la herramienta. Un carro puede salir varias veces el
// mismo día.

/// Un carro activo con sus salidas de hoy (`Salida::vehiculos`).
class CarroSalida {
  CarroSalida.fromJson(Map<String, dynamic> j)
      : id = aInt(j['id']),
        nombre = aTexto(j['nombre']).trim(),
        placa = aTexto(j['placa']).trim(),
        detalle = aTexto(j['detalle']).trim(),
        hoy = aInt(j['hoy']),
        revisionDiariaHoy = j.containsKey('revision_diaria_hoy') && j['revision_diaria_hoy'] != null
            ? aBool(j['revision_diaria_hoy'])
            : true,
        ultima = j['ultima'] is Map<String, dynamic>
            ? (
                hora: aTexto((j['ultima'] as Map<String, dynamic>)['hora']).trim(),
                destino: aTexto((j['ultima'] as Map<String, dynamic>)['destino']).trim(),
                por: aTexto((j['ultima'] as Map<String, dynamic>)['por']).trim(),
              )
            : null;

  final int id;
  final String nombre;
  final String placa;
  final String detalle;

  /// Si ya tiene hecha la revisión diaria de hoy (por defecto `true` si el servidor no lo envía).
  final bool revisionDiariaHoy;

  /// Las salidas de hoy y la última (la de arriba de la lista del servidor).
  int hoy;
  ({String hora, String destino, String por})? ultima;
}

enum FaseSalida { carros, salida, listo }

/// Lo escrito y tomado para un carro sin enviar todavía.
class _Borrador {
  String destino = '';
  String observacion = '';
  final fotos = <String, File>{};

  bool get vacio => destino.trim().isEmpty && observacion.trim().isEmpty && fotos.isEmpty;
}

class SalidaVehiculoEstado extends ChangeNotifier {
  SalidaVehiculoEstado(this.api, {this.conv = 0});

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí, si ese chat tiene la herramienta.
  final int conv;

  bool cargando = false;
  String? error;
  bool errorFijo = false;

  List<CarroSalida> vehiculos = const [];

  /// Los destinos más usados de los últimos 60 días (`Salida::destinosRecientes`), para ponerlos a un toque.
  List<String> destinos = const [];
  List<({String clave, String nombre})> angulos = angulosDe(null);
  String hoy = '';
  int usuario = 0;
  int bytes = 5000000;

  FaseSalida fase = FaseSalida.carros;
  CarroSalida? carro;

  /// Lo que falta, en rojo: la clave de una vista, `destino` o ''.
  String falta = '';
  bool enviando = false;
  double progreso = 0;

  /// La salida que se acaba de marcar: el «Listo».
  ({int id, String nombre, String hora, String destino})? hecho;

  int marcadas = 0;
  String _ultimoMensaje = '';

  /// Lo escrito y tomado sin enviar, por carro: volver a la lista o abrir otro no se lo lleva (la web lo guarda en el
  /// teléfono, `sv-<usuario>-<carro>`).
  final _borradores = <int, _Borrador>{};

  /// Hay una salida a medias (fotos o algo escrito) sin marcar: vive solo en memoria y salir se la lleva.
  bool get haySinEnviar => _borradores.values.any((b) => !b.vacio);

  /// La clave del envío (`cliente_uuid`, `App\Vehiculos\Diario\ClaveDeEnvio`), como la web: la MISMA en los reintentos,
  /// para que si el servidor guardó y la respuesta no llegó, el reintento reciba lo mismo (`repetido`) y no marque otra
  /// salida; se olvida al marcarla bien y al elegir un carro.
  String? _claveEnvio;

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> abrir() async {
    cargando = true;
    error = null;
    errorFijo = false;
    _avisar();
    try {
      leer(await api.get('/salida-vehiculo/inicio', query: {'conv': '$conv'}));
    } on ApiError catch (e) {
      error = errorDeInicio(e, sinInstalar: 'Marcar salida todavía no está instalado.');
      errorFijo = e.status == 403 || e.status == 404;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    vehiculos = [for (final m in aListaDeMapas(r['vehiculos'])) CarroSalida.fromJson(m)]..removeWhere((v) => v.id <= 0);
    destinos = r['destinos'] is List ? [for (final d in r['destinos'] as List) aTexto(d).trim()].where((d) => d.isNotEmpty).toList() : const [];
    angulos = angulosDe(r['angulos']);
    hoy = aTexto(r['hoy']);
    usuario = aInt(r['usuario']);
    bytes = aInt(r['bytes']) > 0 ? aInt(r['bytes']) : 5000000;
  }

  /// En el orden del servidor (marca, modelo, placa), como la web. [q] busca por modelo o placa, sin acentos.
  List<CarroSalida> lista([String q = '']) {
    final buscado = sinAcentos(q.trim());
    if (buscado.isEmpty) return vehiculos;
    return [for (final v in vehiculos) if (sinAcentos('${v.nombre} ${v.placa} ${v.detalle}').contains(buscado)) v];
  }

  int get salidasDeHoy => vehiculos.fold(0, (t, v) => t + v.hoy);

  // ── Moverse ──

  _Borrador get _b => _borradores.putIfAbsent(carro?.id ?? 0, _Borrador.new);

  /// Abre un carro. True si ya había algo suyo sin enviar. No deja pasar si falta la revisión diaria de hoy.
  bool elegir(CarroSalida v) {
    if (!v.revisionDiariaHoy) return false;
    carro = v;
    falta = '';
    _claveEnvio = null;
    fase = FaseSalida.salida;
    _avisar();
    return !_b.vacio;
  }

  /// Atrás: de la salida a los carros (lo escrito se queda). False en los carros o en el «Listo» (se sale).
  bool atras() {
    if (enviando) return true;
    if (fase != FaseSalida.salida) return false;
    fase = FaseSalida.carros;
    falta = '';
    _avisar();
    return true;
  }

  /// «Marcar otra salida», desde el «Listo».
  void otra() {
    carro = null;
    hecho = null;
    falta = '';
    fase = FaseSalida.carros;
    _avisar();
  }

  String? get avisoParaElChat => marcadas == 0 ? null : (marcadas == 1 ? _ultimoMensaje : '$marcadas salidas marcadas.');

  // ── Lo de la salida ──

  String get destino => _b.destino;
  String get observacion => _b.observacion;
  set observacion(String t) => _b.observacion = t;
  Map<String, File> get fotos => _b.fotos;

  void ponerDestino(String t) {
    _b.destino = t;
    if (falta == 'destino' && t.trim().length >= 3) falta = '';
    _avisar();
  }

  int get cuantas => angulos.where((a) => fotos[a.clave] != null).length;
  bool get listas => cuantas == angulos.length;
  List<({String clave, String nombre})> get faltan => [for (final a in angulos) if (fotos[a.clave] == null) a];
  String get siguienteVista => faltan.firstOrNull?.clave ?? '';
  String nombreDe(String clave) => angulos.where((a) => a.clave == clave).firstOrNull?.nombre ?? clave;

  /// Pone la foto de una vista. Null si quedó; si no, por qué (pasa del tope del servidor, `bytes`).
  String? ponerFoto(String clave, File f) {
    if (fase != FaseSalida.salida || !angulos.any((a) => a.clave == clave)) return null;
    final int largo;
    try {
      largo = f.lengthSync();
    } on FileSystemException {
      return 'La foto de «${nombreDe(clave)}» no se pudo leer: tómala otra vez.';
    }
    if (largo > bytes) return 'La foto de «${nombreDe(clave)}» pasa de ${(bytes / 1000000).round()} MB: tómala otra vez.';
    _b.fotos[clave] = f;
    if (falta == clave) falta = '';
    _avisar();
    return null;
  }

  void _alProgreso(double p) {
    final antes = (progreso * 100).floor();
    progreso = p;
    if ((p * 100).floor() != antes) _avisar();
  }

  /// El destino como lo guarda el servidor: sin espacios de más (`Salida::limpiarDestino`).
  static String limpiarDestino(String d) => d.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Una foto que ya no está en el teléfono (Android vacía la caché donde la deja la cámara) sale de las tomadas y su vista
  /// queda en rojo, como si el servidor la hubiera rechazado: así se sabe cuál repetir. Se mira antes de enviar.
  String? _fotoPerdida() {
    for (final a in angulos) {
      final f = _b.fotos[a.clave];
      if (f != null && !f.existsSync()) {
        _b.fotos.remove(a.clave);
        falta = a.clave;
        _avisar();
        return 'La foto de «${a.nombre}» ya no está en el teléfono: tómala otra vez.';
      }
    }
    return null;
  }

  /// Marca la salida. Null si quedó (y pasa al «Listo»); si no, el mensaje, con lo que falta en rojo. Primero las fotos y
  /// luego el destino, como la web.
  Future<String?> marcar() async {
    final c = carro;
    if (c == null || enviando || fase != FaseSalida.salida) return null;
    final perdida = _fotoPerdida();
    if (perdida != null) return perdida;
    final k = siguienteVista;
    if (k.isNotEmpty) {
      falta = k;
      _avisar();
      return 'Falta la foto: ${nombreDe(k).toLowerCase()}.';
    }
    final d = limpiarDestino(destino);
    if (d.length < 3) {
      falta = 'destino';
      _avisar();
      return 'Escribe a dónde va.';
    }
    if (d.length > 200) {
      falta = 'destino';
      _avisar();
      return 'El destino es demasiado largo (hasta 200 letras).';
    }
    final fotos = Map<String, File>.of(this.fotos);
    enviando = true;
    progreso = 0;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/salida-vehiculo',
        campos: {'vehiculo_id': '${c.id}', 'destino': d, 'observacion': observacion.trim(), 'conv': '$conv', 'cliente_uuid': _claveEnvio ??= nuevoUuid()},
        archivos: [for (final a in angulos) fotoDeVista('fotos', a.clave, fotos[a.clave]!)],
        alProgreso: _alProgreso,
      );
      enviando = false;
      if (r['ok'] == false) return _fallo(r);
      final hora = aTexto(r['hora']).trim();
      hecho = (id: aInt(r['id']), nombre: c.nombre, hora: hora, destino: d);
      // La lista, como la dejaría el servidor: una salida más hoy, y el destino nuevo de primero entre los de un toque.
      c.hoy++;
      c.ultima = (hora: hora, destino: d, por: '');
      if (!destinos.contains(d)) destinos = [d, ...destinos].take(8).toList();
      _borradores.remove(c.id);
      _claveEnvio = null;
      marcadas++;
      final msg = aTexto(r['msg']).trim();
      _ultimoMensaje = msg.isEmpty ? 'Salida de ${c.nombre} marcada.' : msg;
      fase = FaseSalida.listo;
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      final propio = errorDeEnvio(e, sinRed: 'Sin conexión: no se marcó. Tus fotos siguen aquí; vuelve a intentarlo.');
      if (propio != null) {
        _avisar();
        return propio;
      }
      return _fallo({'msg': e.mensaje, ...?e.cuerpo});
    }
  }

  /// Lo que el servidor rechazó: si dice qué vista (`angulo`), esa se vuelve a tomar (sale de las tomadas y queda en rojo);
  /// si dice que es el destino (`campo`), se marca el destino.
  String _fallo(Map<String, dynamic> r) {
    final angulo = aTexto(r['angulo']);
    if (angulos.any((a) => a.clave == angulo)) {
      _b.fotos.remove(angulo);
      falta = angulo;
    } else if (aTexto(r['campo']) == 'destino') {
      falta = 'destino';
    }
    _avisar();
    final m = aTexto(r['msg']).trim();
    return m.isEmpty ? 'No se pudo marcar la salida.' : m;
  }

  void cerrar() => _cerrado = true;
}
