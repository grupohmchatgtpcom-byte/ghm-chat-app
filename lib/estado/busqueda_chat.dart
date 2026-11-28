import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// Un resultado de la lista del buscador: quién lo escribió, cuándo y el trozo del texto donde está lo buscado.
class ResultadoBusqueda {
  const ResultadoBusqueda({
    required this.id,
    required this.autor,
    required this.fecha,
    required this.texto,
    this.usuarioId = 0,
    this.esMio,
    this.tipo = 'texto',
  });

  factory ResultadoBusqueda.fromJson(Map<String, dynamic> j) => ResultadoBusqueda(
        id: aInt(j['id']),
        autor: aTexto(j['autor']).trim(),
        fecha: DateTime.tryParse(aTexto(j['fecha']).trim().replaceFirst(' ', 'T')),
        texto: aTexto(j['texto']).trim(),
        usuarioId: aInt(j['usuario_id']),
        esMio: j.containsKey('es_mio') ? aBool(j['es_mio']) : null,
        tipo: aTexto(j['tipo']).trim().isEmpty ? 'texto' : aTexto(j['tipo']).trim(),
      );

  final int id;
  final String autor;
  final DateTime? fecha;
  final String texto;
  final String tipo;

  /// Quién lo escribió (0 = el sistema). Un servidor de antes del 14 nov 2026 no lo manda.
  final int usuarioId;

  /// Si es mío («Tú» en la lista, como Telegram). Null si el servidor no lo dice: entonces se compara el nombre.
  final bool? esMio;
}

/// El buscador de un chat en el servidor (13 nov 2026, la web: `ajax_buscar_mensajes`): busca en TODA la conversación,
/// hasta su primer mensaje, en lo que esa persona puede ver (el texto, el autor y el nombre del adjunto; sin distinguir
/// mayúsculas ni tildes). Trae [ids], hasta 500, del más viejo al más nuevo, para las flechas, y la lista de [items] de 40
/// en 40, del más nuevo al más viejo ([masResultados]). Una respuesta que llega de una búsqueda vieja se descarta.
class BusquedaChat extends ChangeNotifier {
  BusquedaChat(this.api, this.conv);

  final Api api;
  final int conv;

  /// Lo que se buscó en el servidor (lo que dicen [ids] e [items]).
  String q = '';
  String filtro = '';
  List<int> ids = const [];

  /// El servidor cortó en su tope de 500: el contador dice «de 500+».
  bool tope = false;
  List<ResultadoBusqueda> items = const [];
  bool hayMasItems = false;

  /// Esperando la respuesta de [buscar].
  bool buscando = false;
  bool cargandoMas = false;

  /// La última página de la lista no llegó: no se vuelve a pedir sola (la lista dice «Reintentar»), o sin red se pedía en
  /// bucle cada vez que se pintaba el final.
  bool errorMas = false;

  /// La búsqueda en el servidor no salió (sin red, un servidor viejo): queda lo encontrado en lo cargado.
  String? error;

  int _gen = 0;
  bool _cerrada = false;

  /// Busca [texto] (y/o [filtro]: `fichas`, `fotos`, `archivos`) en todo el chat.
  Future<bool> buscar(String texto, {String filtro = ''}) async {
    final gen = ++_gen;
    q = texto;
    this.filtro = filtro;
    buscando = true;
    error = null;
    errorMas = false;
    _avisar();
    try {
      final r = await api.get('/ajax/buscar_mensajes', query: {
        'conv': '$conv',
        'q': texto,
        if (filtro.isNotEmpty) 'filtro': filtro,
      });
      if (gen != _gen || _cerrada) return false;
      if (r['ok'] == false) throw ApiError(200, aTexto(r['error']).isEmpty ? 'No se pudo buscar en todo el chat.' : aTexto(r['error']));
      ids = [for (final x in (r['ids'] is List ? r['ids'] as List : const [])) aInt(x)].where((i) => i > 0).toList();
      tope = aBool(r['tope']);
      items = aListaDeMapas(r['items']).map(ResultadoBusqueda.fromJson).where((x) => x.id > 0).toList();
      hayMasItems = aBool(r['hay_mas_items']);
    } on ApiError catch (e) {
      if (gen != _gen || _cerrada) return false;
      error = e.sinRed ? '${e.avisoCorto}: se buscó solo en lo cargado.' : e.mensaje;
      ids = const [];
      tope = false;
      items = const [];
      hayMasItems = false;
    }
    buscando = false;
    _avisar();
    return true;
  }

  /// Los siguientes 40 de la lista, más viejos que el último que hay (`antes`). Si la última no llegó ([errorMas]), solo
  /// con [reintentar] (el botón de la lista).
  Future<void> masResultados({bool reintentar = false}) async {
    if (!hayMasItems || cargandoMas || items.isEmpty || buscando || (errorMas && !reintentar)) return;
    final gen = _gen;
    cargandoMas = true;
    errorMas = false;
    _avisar();
    try {
      final r = await api.get('/ajax/buscar_mensajes', query: {
        'conv': '$conv',
        'q': q,
        if (filtro.isNotEmpty) 'filtro': filtro,
        'antes': '${items.last.id}',
      });
      if (gen != _gen || _cerrada) return;
      if (r['ok'] == false) throw ApiError(200, aTexto(r['error']).isEmpty ? 'No se pudieron traer más resultados.' : aTexto(r['error']));
      final ya = items.map((x) => x.id).toSet();
      items = [...items, ...aListaDeMapas(r['items']).map(ResultadoBusqueda.fromJson).where((x) => x.id > 0 && !ya.contains(x.id))];
      hayMasItems = aBool(r['hay_mas_items']);
    } on ApiError {
      if (gen == _gen) errorMas = true;
    } finally {
      if (gen == _gen) cargandoMas = false;
    }
    _avisar();
  }

  /// Se escribió otra cosa (o se cerró el buscador): lo de antes ya no vale.
  void limpiar() {
    _gen++;
    q = '';
    filtro = '';
    ids = const [];
    tope = false;
    items = const [];
    hayMasItems = false;
    buscando = false;
    cargandoMas = false;
    errorMas = false;
    error = null;
    _avisar();
  }

  void _avisar() {
    if (!_cerrada) notifyListeners();
  }

  @override
  void dispose() {
    _cerrada = true;
    super.dispose();
  }
}
