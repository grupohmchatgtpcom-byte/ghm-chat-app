import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';
import 'checkin_equipos_estado.dart' show CheckinEquiposEstado;
import 'checkin_llaves_estado.dart' show puertasDelJuego;

// Registrar y editar un juego de llaves (app 0.9.35, 11 nov 2026), un paso a la vez: dónde están, el juego (cuántas llaves
// y su foto), cuántas puertas abre, cada puerta (su nombre, la foto de la puerta y la de la llave frente a ella) y revisar.
//
// Guarda en `checkin-llaves/juegos` (o `…/juegos/{id}` al editar), con las fotos antes, por tandas de 10, en el mismo lote:
// `foto[juego]`, `foto[puerta_<n>]` y `foto[llave_<n>]`, con `n` la posición de la puerta. Al editar, una foto que no se
// cambia no viaja y el servidor se queda la que había; una puerta que ya no va se quita del juego.
//
// Lo llenado se queda en el teléfono con sus fotos (`Borrador`, 3 días).

/// Una puerta en el formulario. La que ya existía trae su [id] y sus fotos guardadas ([urlPuerta], [urlLlave]); cambiarlas
/// es opcional. Una nueva lleva 0 y necesita las dos fotos.
class PuertaEnFormulario {
  PuertaEnFormulario({this.id = 0, this.nombre = '', this.urlPuerta = '', this.urlLlave = '', this.fotoPuerta, this.fotoLlave});

  final int id;
  String nombre;
  final String urlPuerta;
  final String urlLlave;
  File? fotoPuerta;
  File? fotoLlave;

  bool get conFotoPuerta => fotoPuerta != null || urlPuerta.isNotEmpty;
  bool get conFotoLlave => fotoLlave != null || urlLlave.isNotEmpty;
}

enum PasoJuego { donde, juego, puertas, puerta, revisar, listo }

/// Los nombres de un toque para una puerta.
const frasesDeNombre = ['Santamaría', 'Puerta principal', 'Reja', 'Puerta trasera', 'Oficina', 'Depósito'];

class JuegoLlavesEstado extends ChangeNotifier {
  /// Con [juego] (un JuegoDetalle), lo edita.
  JuegoLlavesEstado(this.api, {Map<String, dynamic>? juego, this.conv = 0, this.local, this.miId = 0}) : detalle = juego {
    _deCero();
  }

  final Api api;
  final Map<String, dynamic>? detalle;
  final int conv;
  final AlmacenLocal? local;
  final int miId;

  static const vigencia = Duration(days: 3);
  static const tanda = 10;
  static const maxLlaves = 999;
  static const maxPuertas = 30;

  int get id => aInt(detalle?['id']);
  bool get editando => id > 0;
  String get codigo => aTexto(detalle?['codigo']);
  String get _ruta => editando ? '/checkin-llaves/juegos/$id' : '/checkin-llaves/juegos';

  String ubicacion = '';
  String direccion = '';
  String nota = '';
  int llaves = 1;
  File? fotoJuego;
  String urlJuego = '';
  List<PuertaEnFormulario> puertas = [PuertaEnFormulario()];

  /// Al editar se empieza por «Revisar», con todo a la vista; al registrar, por el principio.
  PasoJuego paso = PasoJuego.donde;

  /// La puerta en pantalla.
  int i = 0;
  bool haciaAtras = false;

  /// Se recuperó lo que se llevaba sin guardar.
  bool recuperado = false;

  bool enviando = false;
  String enviandoTitulo = '';
  String enviandoTexto = '';
  String enviandoDetalle = '';
  double enviandoAvance = 0;

  /// La respuesta del guardado: id, codigo, msg, juego.
  Map<String, dynamic>? hecho;

  Borrador? _borrador;
  String? _lote;
  final _subidas = <String, String>{};
  bool _cerrado = false;

  /// Se cambió algo: solo entonces se guarda el borrador (abrir y salir no deja «lo que llevabas»).
  bool _tocado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Lo que dice el servidor del juego que se edita, o nada si es nuevo.
  void _deCero() {
    final d = detalle;
    fotoJuego = null;
    if (d == null || aInt(d['id']) <= 0) {
      ubicacion = '';
      direccion = '';
      nota = '';
      llaves = 1;
      urlJuego = '';
      puertas = [PuertaEnFormulario()];
      paso = PasoJuego.donde;
    } else {
      ubicacion = aTexto(d['ubicacion']);
      direccion = aTexto(d['direccion']);
      nota = aTexto(d['nota']);
      llaves = max(1, aInt(d['llaves']));
      urlJuego = aTexto(d['foto']);
      puertas = [
        for (final p in puertasDelJuego(d)) PuertaEnFormulario(id: p.id, nombre: p.nombre, urlPuerta: p.fotoPuerta, urlLlave: p.fotoLlave),
      ];
      if (puertas.isEmpty) puertas = [PuertaEnFormulario()];
      paso = PasoJuego.revisar;
    }
    i = 0;
  }

  PuertaEnFormulario? get puerta => paso == PasoJuego.puerta && i >= 0 && i < puertas.length ? puertas[i] : null;

  // ── Lo que falta ───────────────────────────────────────────

  String? faltaEnDonde() {
    if (ubicacion.trim().isEmpty) return 'Escribe dónde están las llaves.';
    if (direccion.trim().isEmpty) return 'Escribe la dirección.';
    return null;
  }

  String? faltaEnJuego() => fotoJuego == null && urlJuego.isEmpty ? 'Falta la foto del juego de llaves.' : null;

  String? faltaEnPuerta(int k) {
    final p = puertas[k];
    if (p.nombre.trim().isEmpty) return 'Escribe el nombre de la puerta.';
    if (!p.conFotoPuerta) return 'Falta la foto de la puerta.';
    if (!p.conFotoLlave) return 'Falta la foto de la llave frente a su puerta.';
    return null;
  }

  bool puertaCompleta(int k) => faltaEnPuerta(k) == null;

  // ── Moverse ────────────────────────────────────────────────

  void _ir(PasoJuego p, {bool atras = false}) {
    paso = p;
    haciaAtras = atras;
    // «Recuperamos lo que llevabas» se dice hasta que se sigue adelante.
    if (!atras) recuperado = false;
    if (_tocado) _borrador?.guardarPronto(_datos);
    _avisar();
  }

  /// Seguir. Devuelve lo que falta, o null si pasó. «Revisar» no avanza: ahí se guarda.
  String? siguiente() {
    switch (paso) {
      case PasoJuego.donde:
        final f = faltaEnDonde();
        if (f != null) return f;
        _ir(PasoJuego.juego);
      case PasoJuego.juego:
        final f = faltaEnJuego();
        if (f != null) return f;
        _ir(PasoJuego.puertas);
      case PasoJuego.puertas:
        i = 0;
        _ir(PasoJuego.puerta);
      case PasoJuego.puerta:
        final f = faltaEnPuerta(i);
        if (f != null) return f;
        if (i < puertas.length - 1) {
          i++;
          _ir(PasoJuego.puerta);
        } else {
          _ir(PasoJuego.revisar);
        }
      default:
        break;
    }
    return null;
  }

  /// Atrás. False si hay que salir: desde el primer paso, o desde «Revisar» al editar (es por donde se entra).
  bool atras() {
    if (enviando) return true;
    switch (paso) {
      case PasoJuego.donde:
      case PasoJuego.listo:
        return false;
      case PasoJuego.juego:
        _ir(PasoJuego.donde, atras: true);
      case PasoJuego.puertas:
        _ir(PasoJuego.juego, atras: true);
      case PasoJuego.puerta:
        if (i > 0) {
          i--;
          _ir(PasoJuego.puerta, atras: true);
        } else {
          _ir(PasoJuego.puertas, atras: true);
        }
      case PasoJuego.revisar:
        if (editando) return false;
        i = puertas.length - 1;
        _ir(PasoJuego.puerta, atras: true);
    }
    return true;
  }

  /// A ese paso (y a esa puerta), desde «Revisar».
  void irA(PasoJuego p, [int k = 0]) {
    if (p == PasoJuego.puerta) {
      if (k < 0 || k >= puertas.length) return;
      i = k;
    }
    _ir(p, atras: true);
  }

  // ── Lo que se llena ────────────────────────────────────────

  void cambiar(VoidCallback cambio) {
    cambio();
    _cambio();
  }

  void cambiarLlaves(int delta) {
    final n = (llaves + delta).clamp(1, maxLlaves);
    if (n == llaves) return;
    llaves = n;
    _cambio();
  }

  /// Más puertas se agregan al final; menos quita las últimas.
  void cambiarPuertas(int delta) {
    final n = (puertas.length + delta).clamp(1, maxPuertas);
    if (n == puertas.length) return;
    if (n < puertas.length) _olvidarLote();
    while (puertas.length < n) {
      puertas.add(PuertaEnFormulario());
    }
    while (puertas.length > n) {
      puertas.removeLast();
    }
    i = min(i, puertas.length - 1);
    _cambio();
  }

  /// «Quitar esta puerta»: al editar, una que ya existía sale del juego al guardar.
  void quitarPuerta(int k) {
    if (puertas.length <= 1 || k < 0 || k >= puertas.length) return;
    puertas.removeAt(k);
    _olvidarLote();
    i = min(i, puertas.length - 1);
    _cambio();
  }

  /// Las posiciones cambiaron: lo que ya subió con el número de otra puerta no puede ir a esta. Se empieza otro lote.
  void _olvidarLote() {
    _lote = null;
    _subidas.clear();
  }

  Future<void> ponerFotoJuego(File f) async {
    fotoJuego = await _copia(f);
    _cambio();
  }

  void quitarFotoJuego() {
    fotoJuego = null;
    _cambio();
  }

  Future<void> ponerFotoPuerta(int k, File f) async {
    puertas[k].fotoPuerta = await _copia(f);
    _cambio();
  }

  Future<void> ponerFotoLlave(int k, File f) async {
    puertas[k].fotoLlave = await _copia(f);
    _cambio();
  }

  void quitarFotoPuerta(int k) {
    puertas[k].fotoPuerta = null;
    _cambio();
  }

  void quitarFotoLlave(int k) {
    puertas[k].fotoLlave = null;
    _cambio();
  }

  Future<File> _copia(File f) async {
    final b = _borrador;
    if (b == null) return f;
    try {
      return File(await b.copiar(f.path));
    } catch (_) {
      return f;
    }
  }

  void _cambio() {
    _tocado = true;
    _borrador?.guardarPronto(_datos);
    _avisar();
  }

  // ── El borrador ────────────────────────────────────────────

  Map<String, dynamic> _datos() => {
        'ubicacion': ubicacion,
        'direccion': direccion,
        'nota': nota,
        'llaves': llaves,
        'foto_juego': fotoJuego?.path ?? '',
        'puertas': [
          for (final p in puertas) {'id': p.id, 'nombre': p.nombre, 'foto_puerta': p.fotoPuerta?.path ?? '', 'foto_llave': p.fotoLlave?.path ?? ''},
        ],
        'paso': paso.name,
        'i': i,
      };

  Future<void> abrir() async {
    final l = local;
    if (l == null || miId <= 0) return;
    final b = Borrador(l, clave: 'u${miId}_borrador_juego_llaves_${editando ? '$id' : 'nuevo'}', vigencia: vigencia);
    _borrador = b;
    final d = await b.leer();
    if (d == null) return;
    restaurar(d);
    recuperado = true;
    _tocado = true;
    _avisar();
  }

  /// Lo guardado, salvo las fotos que ya no estén en el teléfono. Las guardadas en el servidor salen del juego que se edita.
  @visibleForTesting
  void restaurar(Map<String, dynamic> d) {
    File? archivo(dynamic ruta) {
      final r = aTexto(ruta);
      return Borrador.queExisten([r]).isNotEmpty ? File(r) : null;
    }

    final deAntes = {for (final p in puertasDelJuego(detalle ?? const {})) p.id: p};
    ubicacion = aTexto(d['ubicacion']);
    direccion = aTexto(d['direccion']);
    nota = aTexto(d['nota']);
    llaves = aInt(d['llaves']).clamp(1, maxLlaves);
    fotoJuego = archivo(d['foto_juego']);
    final guardadas = [
      for (final g in aListaDeMapas(d['puertas']))
        PuertaEnFormulario(
          id: deAntes.containsKey(aInt(g['id'])) ? aInt(g['id']) : 0,
          nombre: aTexto(g['nombre']),
          urlPuerta: deAntes[aInt(g['id'])]?.fotoPuerta ?? '',
          urlLlave: deAntes[aInt(g['id'])]?.fotoLlave ?? '',
          fotoPuerta: archivo(g['foto_puerta']),
          fotoLlave: archivo(g['foto_llave']),
        ),
    ];
    if (guardadas.isNotEmpty) puertas = guardadas;
    final p = PasoJuego.values.where((x) => x.name == aTexto(d['paso'])).firstOrNull;
    paso = p == null || p == PasoJuego.listo ? (editando ? PasoJuego.revisar : PasoJuego.donde) : p;
    i = aInt(d['i']).clamp(0, puertas.length - 1);
  }

  /// «Empezar de cero»: fuera lo guardado, y otra vez lo del servidor (o nada, si es nuevo).
  Future<void> empezarDeCero() async {
    await _borrador?.descartar();
    _deCero();
    _olvidarLote();
    recuperado = false;
    _tocado = false;
    _avisar();
  }

  // ── Guardar ────────────────────────────────────────────────

  /// Los campos del guardado, sin las fotos: ya están en el lote.
  @visibleForTesting
  Map<String, String> camposDelEnvio(String lote) {
    final c = <String, String>{
      'ubicacion': ubicacion.trim(),
      'direccion': direccion.trim(),
      'cantidad_llaves': '$llaves',
      'nota': nota.trim(),
      'fotos_lote': lote,
      'conv': '$conv',
    };
    for (final (n, p) in puertas.indexed) {
      c['puertas[$n][id]'] = p.id > 0 ? '${p.id}' : '';
      c['puertas[$n][nombre]'] = p.nombre.trim();
    }
    return c;
  }

  /// Las fotos nuevas que faltan por subir: reintentar no repite las que ya llegaron.
  List<({String campo, File archivo})> _porSubir() {
    final l = <({String campo, File archivo})>[
      if (fotoJuego case final f?) (campo: 'foto[juego]', archivo: f),
      for (final (n, p) in puertas.indexed) ...[
        if (p.fotoPuerta case final f?) (campo: 'foto[puerta_$n]', archivo: f),
        if (p.fotoLlave case final f?) (campo: 'foto[llave_$n]', archivo: f),
      ],
    ];
    return l.where((x) => _subidas[x.campo] != x.archivo.path).toList();
  }

  static String _mb(num bytes) => (bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',');

  Future<void> _subirFotos(String lote) async {
    final todas = _porSubir();
    if (todas.isEmpty) return;
    final int peso;
    try {
      peso = todas.fold<int>(0, (s, x) => s + x.archivo.lengthSync());
    } on FileSystemException {
      throw ApiError(422, 'Una de las fotos ya no está en el teléfono: vuelve a tomarla.');
    }
    var subido = 0;
    var listas = 0;
    void cuenta(int enCurso, num bytes) {
      enviandoAvance = peso > 0 ? min(0.99, (subido + bytes) / peso) : 0;
      enviandoDetalle = '${listas + enCurso} de ${todas.length} fotos · ${_mb(subido + bytes)} de ${_mb(peso)} MB';
      _avisar();
    }

    cuenta(0, 0);
    for (var k = 0; k < todas.length; k += tanda) {
      final parte = todas.sublist(k, min(k + tanda, todas.length));
      final pesoParte = parte.fold<int>(0, (s, x) => s + x.archivo.lengthSync());
      final r = await api.enviarConArchivos(
        _ruta,
        campos: {'solo_fotos_lote': '1', 'fotos_lote': lote},
        archivos: [for (final x in parte) (campo: x.campo, archivo: x.archivo, nombre: 'foto.jpg', tipo: 'image/jpeg')],
        alProgreso: (a) => cuenta((parte.length * a).floor(), pesoParte * a),
      );
      if (r['ok'] == false || r['success'] == false) {
        throw ApiError(422, aTexto(r['msg']).isEmpty ? 'No se pudieron subir las fotos.' : aTexto(r['msg']));
      }
      for (final x in parte) {
        _subidas[x.campo] = x.archivo.path;
      }
      subido += pesoParte;
      listas += parte.length;
      cuenta(0, 0);
    }
  }

  /// Adonde está lo que el servidor dice que falta: la puerta `puerta` (su posición, que puede ser 0) o el paso del campo
  /// de `errors`. Su foto se vuelve a subir la próxima vez, por si fue eso lo que no llegó.
  void _saltarA(Map<String, dynamic>? r) {
    if (r == null) return;
    final errores = aMapa(r['errors']).keys.toList();
    int? n = r['puerta'] != null && aTexto(r['puerta']).isNotEmpty ? aInt(r['puerta']) : null;
    if (n == null) {
      for (final k in errores) {
        final m = RegExp(r'^(?:puertas\.(\d+)|foto\.(?:puerta|llave)_(\d+))').firstMatch(k);
        if (m != null) {
          n = int.parse(m.group(1) ?? m.group(2)!);
          break;
        }
      }
    }
    if (n != null && n >= 0 && n < puertas.length) {
      _subidas
        ..remove('foto[puerta_$n]')
        ..remove('foto[llave_$n]');
      irA(PasoJuego.puerta, n);
      return;
    }
    if (errores.any((k) => k == 'ubicacion' || k == 'direccion')) {
      irA(PasoJuego.donde);
    } else if (errores.any((k) => k == 'cantidad_llaves' || k.contains('juego'))) {
      _subidas.remove('foto[juego]');
      irA(PasoJuego.juego);
    }
  }

  /// Guardar. Null si quedó (y [hecho] trae la respuesta); si no, lo que hay que decir, y va a donde falta.
  Future<String?> guardar() async {
    if (enviando) return null;
    final fd = faltaEnDonde();
    if (fd != null) {
      irA(PasoJuego.donde);
      return fd;
    }
    final fj = faltaEnJuego();
    if (fj != null) {
      irA(PasoJuego.juego);
      return fj;
    }
    for (var k = 0; k < puertas.length; k++) {
      final f = faltaEnPuerta(k);
      if (f != null) {
        irA(PasoJuego.puerta, k);
        return f;
      }
    }
    final lote = _lote ??= CheckinEquiposEstado.nuevoLote();
    enviando = true;
    enviandoTitulo = 'Subiendo las fotos';
    enviandoTexto = 'No cierres esta pantalla.';
    enviandoDetalle = '';
    enviandoAvance = 0;
    _avisar();
    try {
      await _subirFotos(lote);
      enviandoTitulo = 'Guardando…';
      enviandoTexto = editando ? 'Ya subió todo. El sistema está guardando los cambios.' : 'Ya subió todo. El sistema está registrando el juego.';
      enviandoAvance = 1;
      _avisar();
      final r = await api.enviarConArchivos(_ruta, campos: camposDelEnvio(lote), archivos: const []);
      enviando = false;
      if (!aBool(r['success']) && !aBool(r['ok'])) {
        _avisar();
        _saltarA(r);
        return aTexto(r['msg']).isEmpty ? 'No se pudo guardar. Lo que llenaste sigue aquí.' : aTexto(r['msg']);
      }
      hecho = r;
      final b = _borrador;
      _borrador = null;
      b?.cerrar();
      if (editando) {
        _avisar();
      } else {
        _ir(PasoJuego.listo);
      }
      await b?.descartar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      if (e.sinRed) return 'Sin conexión: no se guardó. Lo que llenaste sigue aquí; vuelve a intentarlo.';
      if (e.status == 413) return 'Las fotos pesan demasiado juntas: vuelve a intentarlo.';
      _saltarA(e.cuerpo);
      return e.mensaje;
    }
  }

  /// El código del juego guardado.
  String get codigoGuardado => aTexto(hecho?['codigo']).isEmpty ? codigo : aTexto(hecho?['codigo']);

  /// Lo que se le dice a quien lo abrió: «Juego LLV-00007 registrado.».
  String get avisoGuardado {
    final m = aTexto(hecho?['msg']).trim();
    if (editando) return m.isEmpty ? 'Juego $codigoGuardado guardado.' : m;
    return 'Juego $codigoGuardado registrado.';
  }

  void cerrar() {
    final b = _borrador;
    if (b != null) {
      if (_tocado && paso != PasoJuego.listo) unawaited(b.guardar(_datos()));
      b.cerrar();
    }
    _cerrado = true;
  }
}
