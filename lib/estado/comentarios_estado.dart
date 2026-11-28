import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../api/ritmo.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';

/// Lo que dice el botón de comentarios de una ficha: cuántos hay, cuántos no he leído, quién habló último y extracto del último comentario.
class InfoComentarios {
  const InfoComentarios({required this.conteo, required this.sinLeer, required this.autores, this.ultimo});

  final int conteo;
  final int sinLeer;
  final List<({int id, String nombre})> autores;
  final ({String autor, String texto, String en})? ultimo;
}

/// Qué fichas de la conversación tienen conversación de comentarios para mí (`avisos/mios/{tipo}`, las Reglas de
/// notificación). Se pregunta por lotes —una conversación pinta muchas fichas— y se repasa cada 20 segundos mientras
/// el chat está abierto, como el botón de la web; con Ably, cada 2 minutos y al sonar `coment` de una ficha que está
/// aquí (9 nov 2026: era la segundo petición más pedida del servidor). Con la app en segundo plano, nunca. Una ficha sin conversación no enseña el botón: uno que lleva a «no
/// formas parte de nada» es peor que no tenerlo.
class ComentariosEstado extends ChangeNotifier {
  ComentariosEstado(this.api) {
    _timbre = Ritmo.instancia.comentarios.listen((c) {
      if (_ids[c.tipo]?.contains(c.id) ?? false) _pedirPronto();
    });
  }

  final Api api;
  final _ids = <String, Set<int>>{};
  final _info = <String, InfoComentarios>{};
  Timer? _espera;
  Timer? _repaso;
  StreamSubscription<({String tipo, int id})>? _timbre;
  DateTime _ultimo = DateTime(2000);
  bool _cerrado = false;

  void _pedirPronto() {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 250), repasar);
  }

  /// El repaso fijo: cada 20 s; con Ably, cada 2 min. Nunca en segundo plano.
  void _alReloj() {
    final r = Ritmo.instancia;
    if (!r.puedePedir) return;
    if (DateTime.now().difference(_ultimo) < r.cada(const Duration(minutes: 2), const Duration(seconds: 20)) - const Duration(seconds: 1)) return;
    repasar();
  }

  InfoComentarios? de(String tipo, int id) => _info['$tipo:$id'];

  /// Las fichas que se están viendo. Las que no se conocían se preguntan enseguida (en un solo lote por tipo).
  void ver(Iterable<({String tipo, int id})> fichas) {
    var nuevas = false;
    for (final f in fichas) {
      if (f.id <= 0) continue;
      if ((_ids[f.tipo] ??= <int>{}).add(f.id)) nuevas = true;
    }
    if (nuevas) {
      _pedirPronto();
      _repaso ??= Timer.periodic(const Duration(seconds: 20), (_) => _alReloj());
    }
  }

  /// Vuelve a preguntar por todas (al volver de una conversación de comentarios, o cada 20 segundos).
  Future<void> repasar() async {
    if (_ids.isEmpty) return;
    _ultimo = DateTime.now();
    for (final e in _ids.entries.toList()) {
      final lista = e.value.toList();
      // El servidor mira 200 como mucho: se mandan los últimos, que son los que están en pantalla.
      final ids = lista.length > 200 ? lista.sublist(lista.length - 200) : lista;
      try {
        final r = await api.post('/avisos/mios/${e.key}', {for (var i = 0; i < ids.length; i++) 'ids[$i]': '${ids[i]}'});
        if (_cerrado) return;
        final con = (r['ids'] is List ? r['ids'] as List : const []).map(aInt).toSet();
        final conteos = aMapa(r['conteos']);
        final sinLeer = aMapa(r['sin_leer']);
        final autores = aMapa(r['autores']);
        final ultimos = aMapa(r['ultimos']);
        for (final id in ids) {
          final clave = '${e.key}:$id';
          if (!con.contains(id)) {
            _info.remove(clave);
            continue;
          }
          final ultMap = aMapa(ultimos['$id']);
          final ultTxt = aTexto(ultMap['texto']).trim();
          _info[clave] = InfoComentarios(
            conteo: aInt(conteos['$id']),
            sinLeer: aInt(sinLeer['$id']),
            autores: aListaDeMapas(autores['$id']).map((a) => (id: aInt(a['id']), nombre: aTexto(a['nombre']))).toList(),
            ultimo: ultTxt.isEmpty
                ? null
                : (autor: aTexto(ultMap['autor']).trim(), texto: ultTxt, en: aTexto(ultMap['en']).trim()),
          );
        }
      } on ApiError {
        // Sin red: se queda lo que había y el siguiente repaso lo intenta.
      }
    }
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _espera?.cancel();
    _repaso?.cancel();
    _timbre?.cancel();
    super.dispose();
  }
}

/// Un comentario de la conversación de un documento (`Hilo::comentarios`).
class Comentario {
  Comentario({
    required this.id,
    required this.usuarioId,
    required this.autor,
    required this.texto,
    required this.fecha,
    required this.fotos,
    required this.respondeA,
    required this.cita,
    required this.reacciones,
    required this.quienes,
    required this.mia,
    this.enviando = false,
  });

  factory Comentario.fromJson(Map<String, dynamic> j) {
    final cita = j['cita'] is Map<String, dynamic> ? j['cita'] as Map<String, dynamic> : null;
    final quienes = <String, List<({int id, String nombre})>>{};
    for (final e in aMapa(j['quienes']).entries) {
      quienes[e.key] = aListaDeMapas(e.value).map((q) => (id: aInt(q['id']), nombre: aTexto(q['nombre']))).toList();
    }
    return Comentario(
      id: aInt(j['id']),
      usuarioId: aInt(j['user_id']),
      autor: aTexto(j['autor']).trim(),
      texto: aTexto(j['texto']),
      fecha: aFecha(j['fecha']) ?? DateTime.now(),
      fotos: (j['fotos'] is List ? j['fotos'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).toList(),
      respondeA: aInt(j['responde_a']),
      cita: cita == null ? null : (autor: aTexto(cita['autor']), texto: aTexto(cita['texto']), foto: aBool(cita['foto'])),
      reacciones: {for (final e in aMapa(j['reacciones']).entries) e.key: aInt(e.value)},
      quienes: quienes,
      mia: aTexto(j['mias']).isEmpty ? null : aTexto(j['mias']),
    );
  }

  final int id;
  final int usuarioId;
  final String autor;
  final String texto;
  final DateTime fecha;

  /// Las fotos, con su dirección pública entera.
  final List<String> fotos;
  final int respondeA;
  final ({String autor, String texto, bool foto})? cita;
  Map<String, int> reacciones;
  final Map<String, List<({int id, String nombre})>> quienes;

  /// Mi reacción, si puse una.
  String? mia;

  /// El mío mientras sale (el «🕛 enviando» de la web).
  final bool enviando;
}

/// La conversación de comentarios de un documento: el hilo, sus comentarios y la ficha del documento como está hoy
/// (`avisos/hilos/{tipo}/{id}`). Se repasa cada 5 segundos mientras está abierta, como la web.
class HiloEstado extends ChangeNotifier {
  HiloEstado({required this.api, required this.tipo, required this.entidad}) {
    // El timbre `coment` de este documento (9 nov 2026): lo nuevo llega enseguida, sin esperar al repaso.
    _timbre = Ritmo.instancia.comentarios.listen((c) {
      if (c.tipo == tipo && c.id == entidad && !cargando && pendientes.isEmpty) cargar(callado: true);
    });
  }

  final Api api;
  final String tipo;
  final int entidad;

  bool cargando = true;
  String? error;
  int yo = 0;

  /// A quién se puede mencionar en esta conversación: quienes reciben el documento (`?personas=1`, 23 oct 2026). Sus
  /// nombres resaltan las menciones y llenan la lista del «@». No hay @todos en los comentarios.
  List<Miembro> personas = const [];
  List<String> get nombres => [for (final p in personas) p.nombre];

  /// La ficha del documento (el mismo snapshot que el chat pinta en los grupos), o null si no me toca verla.
  Map<String, dynamic>? ficha;
  String titulo = '';

  /// La página del documento en el sistema (web) y mi chat «Tú» (para abrir el pedido desde aquí).
  String enlace = '';
  int convPropia = 0;

  /// El hilo: 0 mientras el documento no tenga conversación (el primer comentario de un pedido la abre).
  int hilo = 0;
  String regla = '';
  final comentarios = <Comentario>[];
  bool hayMas = false;
  bool cargandoAnteriores = false;

  /// A quién respondo.
  Comentario? respondiendo;

  /// Mientras el servidor no conteste lo que acabo de escribir.
  final pendientes = <Comentario>[];
  Timer? _repaso;
  StreamSubscription<({String tipo, int id})>? _timbre;
  DateTime _ultimaCarga = DateTime(2000);
  bool _cerrado = false;

  Future<void> cargar({bool callado = false}) async {
    _ultimaCarga = DateTime.now();
    if (!callado) {
      cargando = true;
      error = null;
      _avisar();
    }
    try {
      final r = await api.get('/avisos/hilos/$tipo/$entidad', query: personas.isEmpty ? const {'personas': '1'} : null);
      yo = aInt(r['yo']);
      if (r['personas'] is List) {
        personas = [
          for (final p in aListaDeMapas(r['personas']))
            if (aTexto(p['nombre']).trim().isNotEmpty) Miembro(id: aInt(p['id']), nombre: aTexto(p['nombre']).trim(), cargo: aTexto(p['cargo']), yo: aInt(p['id']) == yo),
        ];
      }
      final doc = aMapa(r['documento']);
      ficha = doc['ficha'] is Map<String, dynamic> ? doc['ficha'] as Map<String, dynamic> : null;
      titulo = aTexto(doc['titulo']).trim();
      enlace = aTexto(doc['link']).trim();
      convPropia = aInt(doc['conv']);
      final hilos = aListaDeMapas(r['hilos']);
      if (hilos.isNotEmpty) {
        final h = hilos.first;
        hilo = aInt(h['id']);
        regla = aTexto(h['regla']).trim();
        final nuevos = aListaDeMapas(h['comentarios']).map(Comentario.fromJson).toList();
        // Al repasar se conservan los anteriores ya bajados: la página trae solo los últimos 50.
        final viejos = comentarios.where((c) => nuevos.isEmpty || c.id < nuevos.first.id).toList();
        comentarios
          ..clear()
          ..addAll(viejos)
          ..addAll(nuevos);
        if (!callado || viejos.isEmpty) hayMas = aBool(h['hay_mas']);
      }
      error = null;
    } on ApiError catch (e) {
      if (!callado) error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
    }
    cargando = false;
    _avisar();
    // Cada 5 s; con Ably, cada 30 s (el timbre trae lo nuevo). Con la app en segundo plano, nunca.
    _repaso ??= Timer.periodic(const Duration(seconds: 5), (_) {
      final r = Ritmo.instancia;
      if (!r.puedePedir || cargando || pendientes.isNotEmpty) return;
      if (DateTime.now().difference(_ultimaCarga) < r.cada(const Duration(seconds: 30), const Duration(seconds: 5)) - const Duration(milliseconds: 500)) return;
      cargar(callado: true);
    });
  }

  Future<void> cargarAnteriores() async {
    if (!hayMas || cargandoAnteriores || hilo == 0 || comentarios.isEmpty) return;
    cargandoAnteriores = true;
    _avisar();
    try {
      final r = await api.get('/avisos/hilo/$hilo/anteriores', query: {'antes_de': '${comentarios.first.id}'});
      final viejos = aListaDeMapas(r['comentarios']).map(Comentario.fromJson).where((c) => !comentarios.any((x) => x.id == c.id)).toList();
      comentarios.insertAll(0, viejos);
      hayMas = aBool(r['hay_mas']);
    } on ApiError {
      // Se reintenta al volver a tocar.
    }
    cargandoAnteriores = false;
    _avisar();
  }

  /// Escribe un comentario (con hasta 4 fotos). Un pedido sin conversación la abre con el primero (hilo 0 +
  /// `pedido_id`, como Mi panel). Devuelve el error, o null.
  Future<String?> comentar(String texto, {List<File> fotos = const [], required String miNombre}) async {
    final limpio = texto.trim();
    if (limpio.isEmpty && fotos.isEmpty) return 'Escribe algo o adjunta una foto.';
    if (hilo == 0 && tipo != 'pedido') return 'Ya no formas parte de ninguna conversación sobre este documento.';
    if (hilo == 0 && limpio.isEmpty) return 'Escribe algo.';
    final cita = respondiendo;
    final provisional = Comentario(
      id: 0,
      usuarioId: yo,
      autor: miNombre,
      texto: limpio,
      fecha: DateTime.now(),
      fotos: const [],
      respondeA: cita?.id ?? 0,
      cita: cita == null ? null : (autor: cita.autor, texto: cita.texto, foto: cita.fotos.isNotEmpty),
      reacciones: {},
      quienes: const {},
      mia: null,
      enviando: true,
    );
    pendientes.add(provisional);
    respondiendo = null;
    _avisar();
    final campos = <String, String>{
      'texto': limpio,
      if (cita != null) 'responde_a': '${cita.id}',
      if (hilo == 0) 'pedido_id': '$entidad',
    };
    try {
      if (fotos.isEmpty) {
        exigirExito(await api.post('/avisos/hilo/$hilo/comentar', campos));
      } else {
        exigirExito(await api.enviarConFotos('/avisos/hilo/$hilo/comentar', campos: campos, fotos: fotos));
      }
      pendientes.remove(provisional);
      await cargar(callado: true);
      return null;
    } on ApiError catch (e) {
      pendientes.remove(provisional);
      respondiendo = cita;
      _avisar();
      return e.sinRed ? '${e.avisoCorto}: no se envió. Inténtalo de nuevo.' : e.mensaje;
    }
  }

  /// Pone o quita mi reacción (la misma la quita, otra la cambia). Se ve al momento y se deshace si falla.
  Future<String?> reaccionar(Comentario c, String emoji) async {
    final antes = c.mia;
    final cuentas = Map<String, int>.from(c.reacciones);
    void sumar(String e, int n) {
      final v = (c.reacciones[e] ?? 0) + n;
      if (v <= 0) {
        c.reacciones.remove(e);
      } else {
        c.reacciones[e] = v;
      }
    }

    if (antes != null) sumar(antes, -1);
    if (antes != emoji) sumar(emoji, 1);
    c.mia = antes == emoji ? null : emoji;
    _avisar();
    try {
      final r = exigirExito(await api.post('/avisos/comentario/${c.id}/reaccionar', {'emoji': emoji}));
      c.mia = aTexto(r['emoji']).isEmpty ? null : aTexto(r['emoji']);
      return null;
    } on ApiError catch (e) {
      c.mia = antes;
      c.reacciones = cuentas;
      _avisar();
      return e.sinRed ? '${e.avisoCorto}.' : e.mensaje;
    }
  }

  void responderA(Comentario? c) {
    respondiendo = c;
    _avisar();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _repaso?.cancel();
    _timbre?.cancel();
    super.dispose();
  }
}
