import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/vistas_del_carro.dart' show angulosDe;
import 'checkin_equipos_estado.dart' show sinAcentos;

// «Lavado de carro», del ⊞ (app 0.9.43, 18 nov 2026), la herramienta del chat web (`chat/lavado_vehiculo`): cada carro se
// lava cada 10 días, en DOS tiempos —se empieza con las 4 fotos de antes y se termina con las 4 de después, las mismas
// vistas—, porque lavar toma su rato y nadie tiene que dejar la pantalla abierta mientras tanto.
//
// - El estado de cada carro (vencido, toca, en_curso, pronto, al_dia) lo decide SOLO el servidor
//   (`App\Vehiculos\Diario\Lavado::estado`): aquí se lee, nunca se calcula, o la app diría otra cosa del mismo carro.
// - El lavado empezado vive en el servidor (`en_curso`): se termina desde otro teléfono u otro día, y lo termina quien sea
//   con el permiso. Lo cancela quien lo empezó o quien ve el panel (`puede_cancelar_todo`).
// - Empezar, terminar, cancelar y la lista de carros son los MISMOS métodos de la web con el token
//   (`LavadoVehiculoController`). La ficha la publica el servidor al terminar, en este chat si tiene la herramienta.
// - Lo tomado y no enviado se queda en memoria por carro mientras la herramienta esté abierta (la web lo guarda en el
//   teléfono, `lv-<usuario>-<carro>-antes`): ir atrás o abrir otro carro no se lleva las fotos.

/// El último lavado terminado de un carro (`ultimo`).
class UltimoLavado {
  UltimoLavado.fromJson(Map<String, dynamic> j)
      : id = aInt(j['id']),
        fecha = aTexto(j['fecha']).trim(),
        hace = aInt(j['hace']),
        por = aTexto(j['por']).trim();

  final int id;
  final String fecha;

  /// Hace cuántos días quedó lavado (0 = hoy).
  final int hace;
  final String por;
}

/// El lavado que está en curso en un carro (`en_curso`).
class LavadoEnCurso {
  LavadoEnCurso({required this.id, this.por = '', this.porId = 0, this.fecha = '', this.hora = '', this.antes = const []});

  factory LavadoEnCurso.fromJson(Map<String, dynamic> j) => LavadoEnCurso(
        id: aInt(j['id']),
        por: aTexto(j['por']).trim(),
        porId: aInt(j['por_id']),
        fecha: aTexto(j['fecha']).trim(),
        hora: aTexto(j['hora']).trim(),
        antes: j['antes'] is List ? [for (final x in j['antes'] as List) aTexto(x).trim()] : const [],
      );

  final int id;

  /// Quien lo empezó y su id (para ofrecerle «Cancelar»).
  final String por;
  final int porId;
  final String fecha;
  final String hora;

  /// Las 4 de antes (direcciones enteras), en el orden de las vistas: la guía de las de después.
  final List<String> antes;
}

/// Un carro activo con el estado de su lavado (`Lavado::vehiculos`).
class CarroLavado {
  CarroLavado.fromJson(Map<String, dynamic> j)
      : id = aInt(j['id']),
        nombre = aTexto(j['nombre']).trim(),
        placa = aTexto(j['placa']).trim(),
        detalle = aTexto(j['detalle']).trim(),
        estado = aTexto(j['estado']).trim(),
        vence = aTexto(j['vence']).trim(),
        dias = aInt(j['dias']),
        lavados = aInt(j['lavados']),
        ultimo = j['ultimo'] is Map<String, dynamic> ? UltimoLavado.fromJson(j['ultimo'] as Map<String, dynamic>) : null,
        enCurso = j['en_curso'] is Map<String, dynamic> ? LavadoEnCurso.fromJson(j['en_curso'] as Map<String, dynamic>) : null;

  final int id;
  final String nombre;
  final String placa;
  final String detalle;

  /// vencido | toca | en_curso | pronto | al_dia
  String estado;
  final String vence;

  /// Cuántos días faltan para que le toque (negativo si ya pasó).
  final int dias;
  final int lavados;
  final UltimoLavado? ultimo;
  LavadoEnCurso? enCurso;
}

enum FaseLavado { carros, antes, lavando, despues, listo }

/// Cuántos carros hay en cada estado (`resumen` de `Lavado::vehiculos`).
typedef ResumenLavado = ({int total, int vencidos, int toca, int enCurso, int pronto, int alDia});

/// El estado de un carro que NO se está lavando, por los días que le faltan: el de `Lavado::estado` del servidor
/// (`PRONTO_DIAS` = 2). Solo para el respaldo local cuando la lista al día no llega; la próxima que llegue manda.
String estadoSegunDias(int dias) => dias < 0 ? 'vencido' : (dias == 0 ? 'toca' : (dias <= 2 ? 'pronto' : 'al_dia'));

/// El texto de un inicio que no llegó: sin red se reintenta; sin permiso (403) o sin la tabla en el servidor (404, «…todavía
/// no está instalado») no hay nada que reintentar y se dice tal cual. Un 404 sin ese texto es un servidor sin las rutas.
String errorDeInicio(ApiError e, {required String sinInstalar}) {
  if (e.sinRed) return '${e.avisoCorto}. Toca para reintentar.';
  if (e.status == 404) return e.mensaje.contains('instalad') ? e.mensaje : sinInstalar;
  return e.mensaje;
}

/// El error de un envío con fotos que no llegó a contestar lo suyo (sin red, demasiado grande, el servidor caído), o null
/// si la respuesta trae su propio `msg` (la vista que falla, otro lo empezó…).
String? errorDeEnvio(ApiError e, {required String sinRed}) {
  if (e.sinRed) return sinRed;
  if (e.status == 413) return 'Las fotos pesan demasiado juntas: vuelve a tomar alguna.';
  if (e.status >= 500 && aTexto(e.cuerpo?['msg']).isEmpty) {
    return 'El servidor no pudo guardarlo (error ${e.status}). Tus fotos siguen aquí: vuelve a intentarlo.';
  }
  return null;
}

/// Una foto tal como va en el envío: `antes[frente]` con su nombre y su tipo (el servidor lo vuelve a mirar por el contenido).
({String campo, File archivo, String nombre, String? tipo}) fotoDeVista(String campo, String clave, File f) {
  final ext = f.path.split('.').last.toLowerCase();
  final tipo = switch (ext) { 'png' => 'image/png', 'webp' => 'image/webp', 'heic' => 'image/heic', _ => 'image/jpeg' };
  return (campo: '$campo[$clave]', archivo: f, nombre: '$clave.${tipo == 'image/jpeg' ? 'jpg' : ext}', tipo: tipo);
}

/// «9:44 am», como la hora del servidor (`g:i a`).
String horaComoElServidor(DateTime t) => '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';

class LavadoVehiculoEstado extends ChangeNotifier {
  LavadoVehiculoEstado(this.api, {this.conv = 0});

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí al terminar, si ese chat tiene la herramienta.
  final int conv;

  bool cargando = false;
  String? error;

  /// El error no se arregla reintentando (sin permiso, o la herramienta sin instalar en el servidor).
  bool errorFijo = false;

  List<CarroLavado> vehiculos = const [];
  ResumenLavado resumen = (total: 0, vencidos: 0, toca: 0, enCurso: 0, pronto: 0, alDia: 0);

  /// La fecha de hoy del servidor (la de Caracas).
  String hoy = '';
  int cada = 10;
  int usuario = 0;
  bool puedeCancelarTodo = false;
  List<({String clave, String nombre})> angulos = angulosDe(null);
  int bytes = 5000000;

  FaseLavado fase = FaseLavado.carros;
  CarroLavado? carro;

  /// La vista que falta (en rojo), o ''.
  String falta = '';
  bool enviando = false;
  bool cancelando = false;

  /// Lo que lleva subido el envío, de 0 a 1.
  double progreso = 0;

  /// El lavado que se acaba de terminar: el «Listo».
  ({int id, String nombre, String proximo})? hecho;

  /// Los lavados que se terminaron con la herramienta abierta, y lo que dijo el servidor del último: el aviso del chat.
  int terminados = 0;
  String _ultimoMensaje = '';

  /// Lo tomado sin enviar: por carro las de antes (`v<carro>`), por lavado las de después (`l<lavado>`).
  final _fotos = <String, Map<String, File>>{};
  final _observaciones = <String, String>{};

  /// La clave del envío (`cliente_uuid`, `App\Vehiculos\Diario\ClaveDeEnvio`), como la web: la MISMA en los reintentos,
  /// para que si el servidor guardó y la respuesta no llegó, el reintento reciba lo mismo (`repetido`) y no guarde otro; se
  /// olvida al guardar bien y al elegir un carro (o al pasar a otro envío). Una por envío: empezar y terminar llevan la suya.
  String? _claveEnvio;

  String get _claveDeEnvio => _claveEnvio ??= nuevoUuid();

  /// Hay fotos o una observación sin enviar (viven solo en memoria): salir se las lleva.
  bool get haySinEnviar => _fotos.values.any((m) => m.isNotEmpty) || _observaciones.values.any((t) => t.trim().isNotEmpty);

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  // ── Abrir y leer ──

  Future<void> abrir() async {
    cargando = true;
    error = null;
    errorFijo = false;
    _avisar();
    try {
      leer(await api.get('/lavado-vehiculo/inicio', query: {'conv': '$conv'}));
    } on ApiError catch (e) {
      error = errorDeInicio(e, sinInstalar: 'El lavado de carros todavía no está instalado.');
      errorFijo = e.status == 403 || e.status == 404;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    _leerCarros(r);
    usuario = aInt(r['usuario']);
    puedeCancelarTodo = aBool(r['puede_cancelar_todo']);
    angulos = angulosDe(r['angulos']);
    bytes = aInt(r['bytes']) > 0 ? aInt(r['bytes']) : 5000000;
  }

  void _leerCarros(Map<String, dynamic> r) {
    vehiculos = [for (final m in aListaDeMapas(r['vehiculos'])) CarroLavado.fromJson(m)]..removeWhere((v) => v.id <= 0);
    final s = aMapa(r['resumen']);
    resumen = (
      total: aInt(s['total']),
      vencidos: aInt(s['vencidos']),
      toca: aInt(s['toca']),
      enCurso: aInt(s['en_curso']),
      pronto: aInt(s['pronto']),
      alDia: aInt(s['al_dia']),
    );
    if (aTexto(r['hoy']).isNotEmpty) hoy = aTexto(r['hoy']);
    if (aInt(r['cada']) > 0) cada = aInt(r['cada']);
    // El carro abierto, como está ahora.
    final c = carro;
    if (c != null) carro = vehiculos.where((v) => v.id == c.id).firstOrNull ?? c;
  }

  /// Los carros como están ahora (otro pudo empezar o terminar uno). False si no llegó.
  Future<bool> refrescar() async {
    try {
      _leerCarros(await api.get('/lavado-vehiculo/carros'));
      _avisar();
      return true;
    } on ApiError {
      return false;
    }
  }

  static const _orden = {'en_curso': 0, 'vencido': 1, 'toca': 2, 'pronto': 3, 'al_dia': 4};

  /// Lo urgente arriba, como la web: los que se están lavando (hay que terminarlos), los vencidos, los de hoy y los que
  /// vienen; luego por los días que faltan y por nombre. [q] busca por modelo o placa, sin acentos.
  List<CarroLavado> lista([String q = '']) {
    final buscado = sinAcentos(q.trim());
    final l = [
      for (final v in vehiculos)
        if (buscado.isEmpty || sinAcentos('${v.nombre} ${v.placa} ${v.detalle}').contains(buscado)) v,
    ];
    l.sort((a, b) {
      final o = (_orden[a.estado] ?? 4).compareTo(_orden[b.estado] ?? 4);
      if (o != 0) return o;
      final d = a.dias.compareTo(b.dias);
      return d != 0 ? d : sinAcentos(a.nombre).compareTo(sinAcentos(b.nombre));
    });
    return l;
  }

  // ── Moverse ──

  String get _clave {
    final c = carro;
    if (c == null) return '';
    return fase == FaseLavado.despues ? 'l${c.enCurso?.id ?? 0}' : 'v${c.id}';
  }

  /// Se lavó hace menos de 3 días: la web pregunta antes de empezar otro.
  bool recienLavado(CarroLavado v) => v.enCurso == null && v.ultimo != null && v.ultimo!.hace < 3;

  /// Abre un carro: si se está lavando, el lavado en curso; si no, las fotos de antes. True si ya había fotos suyas.
  bool elegir(CarroLavado v) {
    carro = v;
    falta = '';
    _claveEnvio = null;
    fase = v.enCurso != null ? FaseLavado.lavando : FaseLavado.antes;
    _avisar();
    return fase == FaseLavado.antes && fotos.isNotEmpty;
  }

  /// A las fotos de después. True si ya había alguna.
  bool irADespues() {
    if (carro?.enCurso == null) return false;
    fase = FaseLavado.despues;
    falta = '';
    _avisar();
    return fotos.isNotEmpty;
  }

  /// «Lo termino más tarde»: queda «Lavándose» en el servidor.
  void dejarParaLuego() {
    fase = FaseLavado.carros;
    _avisar();
  }

  /// Atrás un paso. False si ya está en los carros o en el «Listo» (se sale). Mientras se envía no se mueve.
  bool atras() {
    if (enviando) return true;
    switch (fase) {
      case FaseLavado.antes:
      case FaseLavado.lavando:
        fase = FaseLavado.carros;
      case FaseLavado.despues:
        fase = FaseLavado.lavando;
      case FaseLavado.carros:
      case FaseLavado.listo:
        return false;
    }
    falta = '';
    _avisar();
    return true;
  }

  /// «Lavar otro carro», desde el «Listo».
  void otro() {
    carro = null;
    hecho = null;
    falta = '';
    fase = FaseLavado.carros;
    _avisar();
  }

  /// Lo que se le dice al chat al salir: el lavado terminado (su ficha ya está ahí), o null si no se terminó ninguno.
  String? get avisoParaElChat => terminados == 0 ? null : (terminados == 1 ? _ultimoMensaje : '$terminados lavados terminados.');

  /// Puede cancelar el lavado en curso del carro abierto: lo empezó, o ve el panel.
  bool get puedeCancelar {
    final l = carro?.enCurso;
    return l != null && (l.porId == usuario || puedeCancelarTodo);
  }

  // ── Las fotos ──

  /// Las tomadas para lo que está abierto (antes o después), por vista.
  Map<String, File> get fotos => _fotos[_clave] ?? const {};

  String get observacion => _observaciones[_clave] ?? '';
  set observacion(String t) => _observaciones[_clave] = t;

  int get cuantas => angulos.where((a) => fotos[a.clave] != null).length;
  bool get listas => cuantas == angulos.length;

  /// Las vistas sin foto, en orden.
  List<({String clave, String nombre})> get faltan => [for (final a in angulos) if (fotos[a.clave] == null) a];

  /// La primera vista sin foto, o ''.
  String get siguienteVista => faltan.firstOrNull?.clave ?? '';

  String nombreDe(String clave) => angulos.where((a) => a.clave == clave).firstOrNull?.nombre ?? clave;

  /// Las de antes del lavado en curso, por vista: la guía de las de después.
  Map<String, String> get guias {
    final antes = carro?.enCurso?.antes ?? const <String>[];
    return {
      for (var i = 0; i < angulos.length && i < antes.length; i++)
        if (antes[i].isNotEmpty) angulos[i].clave: antes[i],
    };
  }

  /// Pone la foto de una vista. Null si quedó; si no, por qué (pasa del tope del servidor, `bytes`).
  String? ponerFoto(String clave, File f) {
    if (fase != FaseLavado.antes && fase != FaseLavado.despues) return null;
    if (!angulos.any((a) => a.clave == clave)) return null;
    final int largo;
    try {
      largo = f.lengthSync();
    } on FileSystemException {
      return 'La foto de «${nombreDe(clave)}» no se pudo leer: tómala otra vez.';
    }
    if (largo > bytes) return 'La foto de «${nombreDe(clave)}» pasa de ${(bytes / 1000000).round()} MB: tómala otra vez.';
    (_fotos[_clave] ??= {})[clave] = f;
    if (falta == clave) falta = '';
    _avisar();
    return null;
  }

  void _alProgreso(double p) {
    final antes = (progreso * 100).floor();
    progreso = p;
    if ((p * 100).floor() != antes) _avisar();
  }

  /// Lo que falta antes de enviar: marca la primera vista sin foto y lo dice, o null.
  String? _faltaFoto() {
    final k = siguienteVista;
    if (k.isEmpty) return null;
    falta = k;
    _avisar();
    return 'Falta la foto: ${nombreDe(k).toLowerCase()}.';
  }

  // ── Enviar ──

  /// Una foto que ya no está en el teléfono (Android vacía la caché donde la deja la cámara) sale de las tomadas y su vista
  /// queda en rojo, como si el servidor la hubiera rechazado: así se sabe cuál repetir, y no se ve la miniatura de algo que
  /// ya no existe. Se mira antes de enviar. Null si están todas.
  String? _fotoPerdida() {
    final m = _fotos[_clave];
    if (m == null) return null;
    for (final a in angulos) {
      final f = m[a.clave];
      if (f != null && !f.existsSync()) {
        m.remove(a.clave);
        falta = a.clave;
        _avisar();
        return 'La foto de «${a.nombre}» ya no está en el teléfono: tómala otra vez.';
      }
    }
    return null;
  }

  /// El resumen con un carro de más (o de menos, con [n] = -1) en [estado].
  static ResumenLavado _sumar(ResumenLavado r, String estado, int n) => (
        total: r.total,
        vencidos: r.vencidos + (estado == 'vencido' ? n : 0),
        toca: r.toca + (estado == 'toca' ? n : 0),
        enCurso: r.enCurso + (estado == 'en_curso' ? n : 0),
        pronto: r.pronto + (estado == 'pronto' ? n : 0),
        alDia: r.alDia + (estado == 'al_dia' ? n : 0),
      );

  /// Cuando la lista al día no llega después de empezar o cancelar: el carro como lo dejó el servidor, con lo que ya se
  /// sabe, y el resumen con él. La próxima lista que llegue lo pone en su sitio.
  void _ponerLocal(CarroLavado c, String estado, LavadoEnCurso? enCurso) {
    if (c.estado != estado) resumen = _sumar(_sumar(resumen, c.estado, -1), estado, 1);
    c.estado = estado;
    c.enCurso = enCurso;
  }

  /// Empieza el lavado con las 4 de antes. Null si quedó (y pasa a «Lavando»); si no, el mensaje.
  Future<String?> empezar() async {
    final c = carro;
    if (c == null || enviando || fase != FaseLavado.antes) return null;
    final f = _fotoPerdida() ?? _faltaFoto();
    if (f != null) return f;
    final clave = _clave;
    final fotos = Map<String, File>.of(this.fotos);
    enviando = true;
    progreso = 0;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/lavado-vehiculo/iniciar',
        campos: {'vehiculo_id': '${c.id}', 'conv': '$conv', 'cliente_uuid': _claveDeEnvio},
        archivos: [for (final a in angulos) fotoDeVista('antes', a.clave, fotos[a.clave]!)],
        alProgreso: _alProgreso,
      );
      if (r['ok'] == false) {
        enviando = false;
        return await _fallo(r, lavado: 0);
      }
      _fotos.remove(clave);
      _claveEnvio = null;
      // La lista al día dice cómo quedó (con sus fotos de antes); si no llega, se pinta con lo que ya se sabe.
      if (!await refrescar()) {
        _ponerLocal(c, 'en_curso', LavadoEnCurso(id: aInt(r['id']), porId: usuario, fecha: hoy, hora: horaComoElServidor(DateTime.now())));
        carro = c;
      }
      enviando = false;
      fase = carro?.enCurso != null ? FaseLavado.lavando : FaseLavado.carros;
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      final propio = errorDeEnvio(e, sinRed: 'Sin conexión: no se guardó. Tus fotos siguen aquí; vuelve a intentarlo.');
      if (propio != null) {
        _avisar();
        return propio;
      }
      return _fallo({'msg': e.mensaje, ...?e.cuerpo}, lavado: 0);
    }
  }

  /// Termina el lavado en curso con las 4 de después y la observación. Null si quedó (y pasa al «Listo»); si no, el mensaje.
  Future<String?> terminar() async {
    final c = carro;
    final l = c?.enCurso;
    if (c == null || l == null || enviando || fase != FaseLavado.despues) return null;
    final f = _fotoPerdida() ?? _faltaFoto();
    if (f != null) return f;
    final fotos = Map<String, File>.of(this.fotos);
    enviando = true;
    progreso = 0;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/lavado-vehiculo/${l.id}/terminar',
        campos: {'observacion': observacion.trim(), 'conv': '$conv', 'cliente_uuid': _claveDeEnvio},
        archivos: [for (final a in angulos) fotoDeVista('despues', a.clave, fotos[a.clave]!)],
        alProgreso: _alProgreso,
      );
      enviando = false;
      if (r['ok'] == false) return await _fallo(r, lavado: l.id);
      _quedoLavado(
        id: aInt(r['id']) > 0 ? aInt(r['id']) : l.id,
        nombre: c.nombre,
        proximo: aTexto(r['proximo']).trim(),
        mensaje: aTexto(r['msg']).trim(),
      );
      unawaited(refrescar());
      return null;
    } on ApiError catch (e) {
      enviando = false;
      final propio = errorDeEnvio(e, sinRed: 'Sin conexión: no se guardó. Tus fotos siguen aquí; vuelve a intentarlo.');
      if (propio != null) {
        _avisar();
        return propio;
      }
      return _fallo({'msg': e.mensaje, ...?e.cuerpo}, lavado: l.id);
    }
  }

  /// El lavado [id] quedó terminado: suelta lo tomado para él y pasa al «Listo», con el aviso para el chat.
  void _quedoLavado({required int id, required String nombre, required String proximo, required String mensaje}) {
    _fotos.remove('l$id');
    _observaciones.remove('l$id');
    _claveEnvio = null;
    hecho = (
      id: id,
      nombre: nombre,
      proximo: proximo.isNotEmpty ? proximo : DateTime.now().add(Duration(days: cada)).toIso8601String().substring(0, 10),
    );
    terminados++;
    _ultimoMensaje = mensaje.isEmpty ? 'Lavado de $nombre terminado.' : mensaje;
    fase = FaseLavado.listo;
    _avisar();
  }

  /// Lo que el servidor rechazó. Null si, mirado de nuevo, resulta que quedó (el último caso); si no, el mensaje.
  /// - Si dice qué vista (`angulo`: no llegó, no se pudo leer o pesa de más), esa se vuelve a tomar: sale de las tomadas y
  ///   queda en rojo, y el botón de abajo abre la cámara en ella.
  /// - Si no (otro lo empezó, lo terminó o lo canceló mientras tanto), la lista como está ahora decide a dónde ir: el carro
  ///   que ya se está lavando abre su lavado (y las de antes de este teléfono ya no sirven), y un lavado que ya no está en
  ///   curso vuelve a los carros.
  /// - La respuesta perdida: el servidor terminó el lavado pero la respuesta no llegó, y el reintento recibe «Ese lavado ya
  ///   se terminó.». Si ya no está en curso y es el último lavado del carro, quedó: se trata como terminado.
  /// [lavado]: el que se quería terminar (0 al empezar).
  Future<String?> _fallo(Map<String, dynamic> r, {required int lavado}) async {
    final m = aTexto(r['msg']).trim();
    final angulo = aTexto(r['angulo']);
    if (angulos.any((a) => a.clave == angulo)) {
      _fotos[_clave]?.remove(angulo);
      falta = angulo;
    } else if (await refrescar()) {
      final c = carro;
      final ahora = c?.enCurso?.id ?? 0;
      if (c == null || !vehiculos.any((v) => v.id == c.id)) {
        fase = FaseLavado.carros;
      } else if (lavado == 0 && ahora > 0) {
        _fotos.remove('v${c.id}');
        _claveEnvio = null;
        fase = FaseLavado.lavando;
      } else if (lavado > 0 && ahora != lavado && c.ultimo?.id == lavado) {
        _quedoLavado(id: lavado, nombre: c.nombre, proximo: c.vence, mensaje: '');
        return null;
      } else if (lavado > 0 && ahora != lavado) {
        _fotos.remove('l$lavado');
        _observaciones.remove('l$lavado');
        _claveEnvio = null;
        fase = ahora > 0 ? FaseLavado.lavando : FaseLavado.carros;
      }
    }
    _avisar();
    return m.isEmpty ? 'No se pudo guardar el lavado.' : m;
  }

  /// Cancela el lavado en curso del carro abierto (se borran sus fotos de antes en el servidor).
  Future<({bool ok, String msg})> cancelar() async {
    final c = carro;
    final l = c?.enCurso;
    if (c == null || l == null || enviando || cancelando) return (ok: false, msg: '');
    cancelando = true;
    _avisar();
    var ok = false;
    String msg;
    try {
      final r = await api.post('/lavado-vehiculo/${l.id}/cancelar');
      ok = r['ok'] != false;
      msg = aTexto(r['msg']).trim();
    } on ApiError catch (e) {
      if (e.sinRed) {
        cancelando = false;
        _avisar();
        return (ok: false, msg: 'Sin conexión: no se canceló.');
      }
      msg = e.mensaje;
    }
    // Cancelado y sin la lista al día: el carro ya no se está lavando, aunque la lista vieja diga «Lavándose».
    if (!await refrescar() && ok) _ponerLocal(c, estadoSegunDias(c.dias), null);
    cancelando = false;
    // Cancelado, o ya no estaba en curso («ya se terminó», «ya no existe»): a los carros. Si no lo dejó (no lo empezó él),
    // se queda donde está.
    if (ok || carro?.enCurso?.id != l.id) {
      _fotos.remove('l${l.id}');
      _observaciones.remove('l${l.id}');
      _claveEnvio = null;
      fase = FaseLavado.carros;
    }
    _avisar();
    return (ok: ok, msg: msg.isNotEmpty ? msg : (ok ? 'Lavado cancelado.' : 'No se pudo cancelar.'));
  }

  void cerrar() => _cerrado = true;
}
