import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Descuentos del día» del ⊞ (app 0.9.14, 31 oct 2026), la herramienta del chat web (`chat/descuentos_dia`): el modal
// «Descuento del día» de la cabecera por pasos —editar, revisar y listo—. Guarda por los MISMOS métodos del modal
// (`App\Precios\DescuentosDelChat::guardar` → `HomeController::updateTasaDiferencial` y `updateDescuentoDia`) por
// `descuentos-dia` con el token. Aquí solo se lleva lo escrito y se mira lo que la web mira antes de pasar a Revisar
// (porcentaje de 0 a 100, tasa mayor que 0); lo demás lo decide el servidor.
//
// Lo que llega de la base son NÚMEROS; lo que se teclea viaja como texto, con coma o con punto, y vacío es «sin
// descuento» (no cero).

/// Las cuatro filas, en el orden de la web, si el servidor no las manda.
const filasDescuentoDia = {'vendedor': 'Contado BCV', 'credito': 'Crédito BCV', 'divisa_contado': 'Contado \$', 'divisa_credito': 'Crédito \$'};

/// Un número tecleado con coma o con punto; null si está vacío o no es número.
double? numeroDia(String? v) {
  final s = (v ?? '').trim().replaceAll(' ', '').replaceAll(',', '.');
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

/// «12», «12,5»: sin ceros de más, con coma (como `txt` de la web). Vacío si es null.
String textoDia(double? n) {
  if (n == null) return '';
  final t = ((n * 100).round() / 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return t.replaceFirst('.', ',');
}

/// La tasa, con dos decimales y miles con punto («1.010,00»).
String textoTasaDia(double? n) {
  if (n == null) return '--';
  final p = n.toStringAsFixed(2).split('.');
  final entero = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '$entero,${p[1]}';
}

bool _difiere(double? a, double? b) => (a == null) != (b == null) || (a != null && b != null && (a - b).abs() >= 0.005);

/// Un cambio para la lista de «Revisar»: qué, de cuánto y a cuánto.
typedef CambioDia = ({String que, String antes, String ahora});

class DescuentosDiaEstado extends ChangeNotifier {
  DescuentosDiaEstado(this.api);

  final Api api;

  bool cargando = false;
  String? error;
  Map<String, dynamic>? datos;

  /// `editar`, `revisar` o `listo`.
  String fase = 'editar';
  bool enviando = false;

  // Lo escrito (texto, como en las casillas) y lo de antes (números).
  final vendedores = <String, String>{};
  final gerentes = <String, String>{};
  final tasa = <String, String>{};
  final observaciones = <String>[];
  Map<String, double?> _vendedoresAntes = {};
  Map<String, double?> _gerentesAntes = {};
  Map<String, double?> _tasaAntes = {};
  List<String> _obsAntes = [];

  Map<String, String> get filas {
    final f = aMapa(datos?['filas']);
    return f.isEmpty ? filasDescuentoDia : {for (final e in f.entries) e.key: aTexto(e.value)};
  }

  Map<String, dynamic>? get datosTasa => datos?['tasa'] is Map<String, dynamic> ? datos!['tasa'] as Map<String, dynamic> : null;
  bool get conGerentes => datos?['gerentes'] is Map;
  bool get tasaEditable => aBool(datosTasa?['editable']);
  bool get conObservaciones => datos?['observaciones'] is Map;
  int get maxObservaciones => aInt(aMapa(datos?['observaciones'])['max']) > 0 ? aInt(aMapa(datos?['observaciones'])['max']) : 100;
  Map<String, dynamic>? get ultimo => datos?['ultimo'] is Map<String, dynamic> ? datos!['ultimo'] as Map<String, dynamic> : null;

  void _avisar() => notifyListeners();

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('/descuentos-dia/inicio'));
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> d) {
    datos = d;
    double? n(dynamic v) => v == null ? null : aNumONulo(v);
    _vendedoresAntes = {for (final k in filas.keys) k: n(aMapa(d['vendedores'])[k])};
    _gerentesAntes = conGerentes ? {for (final k in filas.keys) k: n(aMapa(d['gerentes'])[k])} : {};
    final t = datosTasa;
    _tasaAntes = t == null ? {} : {'bcv': n(t['bcv']), 'usdt': n(t['usdt'])};
    _obsAntes = conObservaciones ? (aMapa(d['observaciones'])['lista'] is List ? (aMapa(d['observaciones'])['lista'] as List).map(aTexto).toList() : <String>[]) : [];
    _desdeAntes();
    fase = 'editar';
  }

  void _desdeAntes() {
    vendedores
      ..clear()
      ..addAll({for (final e in _vendedoresAntes.entries) e.key: textoDia(e.value)});
    gerentes
      ..clear()
      ..addAll({for (final e in _gerentesAntes.entries) e.key: textoDia(e.value)});
    tasa
      ..clear()
      ..addAll({for (final e in _tasaAntes.entries) e.key: e.value == null ? '' : textoDia(e.value)});
    observaciones
      ..clear()
      ..addAll(_obsAntes.isEmpty && conObservaciones ? [''] : _obsAntes);
  }

  double? antesDe(String grupo, String k) => switch (grupo) {
        'v' => _vendedoresAntes[k],
        'g' => _gerentesAntes[k],
        _ => _tasaAntes[k],
      };

  Map<String, String> _grupo(String g) => switch (g) { 'v' => vendedores, 'g' => gerentes, _ => tasa };

  String valor(String grupo, String k) => _grupo(grupo)[k] ?? '';

  void poner(String grupo, String k, String v) {
    _grupo(grupo)[k] = v;
    _avisar();
  }

  /// «+» y «−» de un porcentaje (de 1 en 1, entre 0 y 100). «−» en 0 lo deja vacío: sin descuento.
  void paso(String grupo, String k, int d) {
    var n = numeroDia(valor(grupo, k));
    if (d > 0) {
      n = n == null ? 1 : (((n + 1) * 100).round() / 100).clamp(0, 100).toDouble();
    } else {
      n = n == null ? null : (n <= 0 ? null : (((n - 1) * 100).round() / 100).clamp(0, 100).toDouble());
    }
    poner(grupo, k, textoDia(n));
  }

  /// ¿Cambió respecto a lo de antes? (un valor mal escrito no cuenta como cambio: es un error)
  bool cambio(String grupo, String k) {
    if (errorDe(grupo, k) != null) return false;
    return _difiere(antesDe(grupo, k), numeroDia(valor(grupo, k)));
  }

  /// Lo que está mal en una casilla, o null.
  String? errorDe(String grupo, String k) {
    final t = valor(grupo, k).trim();
    if (t.isEmpty) return grupo == 't' && tasaEditable && _tasaAntes[k] != null ? 'La tasa no puede quedar vacía.' : null;
    final n = numeroDia(t);
    if (n == null) return 'No es un número.';
    if (grupo == 't') return n <= 0 ? 'La tasa tiene que ser mayor que 0.' : null;
    return n < 0 || n > 100 ? 'De 0 a 100.' : null;
  }

  /// Las que salen en el aviso, en su orden. El orden no es un campo: es el de esta lista, y el servidor lo respeta.
  List<String> get observacionesLimpias => observaciones.map((o) => o.trim()).where((o) => o.isNotEmpty).toList();

  List<String> get _obsAntesLimpias => _obsAntes.map((o) => o.trim()).where((o) => o.isNotEmpty).toList();

  /// También cuenta si solo cambió el orden: `listEquals` compara lugar por lugar.
  bool get obsCambiaron => conObservaciones && !listEquals(observacionesLimpias, _obsAntesLimpias);

  void agregarObservacion() {
    if (observaciones.length >= maxObservaciones) return;
    observaciones.add('');
    _avisar();
  }

  /// Lleva la observación del lugar `de` al lugar `a` (donde queda, contando ya sin ella).
  void moverObservacion(int de, int a) {
    if (de == a || de < 0 || a < 0 || de >= observaciones.length || a >= observaciones.length) return;
    observaciones.insert(a, observaciones.removeAt(de));
    _avisar();
  }

  /// «Quitar»: la última que queda solo se vacía.
  void quitarObservacion(int i) {
    if (i < 0 || i >= observaciones.length) return;
    if (observaciones.length == 1) {
      observaciones[0] = '';
    } else {
      observaciones.removeAt(i);
    }
    _avisar();
  }

  /// El primer campo mal escrito (grupo:llave), o null si todo vale.
  String? get primerError {
    if (tasaEditable) {
      for (final k in const ['bcv', 'usdt']) {
        if (errorDe('t', k) != null) return 't:$k';
      }
    }
    for (final k in filas.keys) {
      if (errorDe('v', k) != null) return 'v:$k';
      if (conGerentes && errorDe('g', k) != null) return 'g:$k';
    }
    return null;
  }

  /// La lista de «Revisar»: antes → después.
  List<CambioDia> get cambios {
    final out = <CambioDia>[];
    String pct(double? n) => n == null ? 'sin dcto.' : '${textoDia(n)} %';
    if (tasaEditable) {
      for (final k in const ['bcv', 'usdt']) {
        if (cambio('t', k)) out.add((que: 'Tasa ${k.toUpperCase()}', antes: textoTasaDia(_tasaAntes[k]), ahora: textoTasaDia(numeroDia(tasa[k]))));
      }
    }
    for (final e in filas.entries) {
      if (cambio('v', e.key)) out.add((que: '${e.value} · Vendedores', antes: pct(_vendedoresAntes[e.key]), ahora: pct(numeroDia(vendedores[e.key]))));
      if (conGerentes && cambio('g', e.key)) out.add((que: '${e.value} · Gerentes', antes: pct(_gerentesAntes[e.key]), ahora: pct(numeroDia(gerentes[e.key]))));
    }
    if (obsCambiaron) {
      final antes = _obsAntesLimpias, ahora = observacionesLimpias;
      // Las mismas en otro lugar: contarlas diría «2 → 2» y parecería que no cambió nada.
      final soloElOrden = listEquals([...antes]..sort(), [...ahora]..sort());
      out.add(soloElOrden ? (que: 'Observaciones', antes: '', ahora: 'Nuevo orden') : (que: 'Observaciones', antes: '${antes.length}', ahora: '${ahora.length}'));
    }
    return out;
  }

  /// Una tasa que se mueve más de 20 % casi siempre es un cero de más o de menos (el aviso ámbar de la web).
  List<String> get avisosTasa {
    final out = <String>[];
    if (!tasaEditable) return out;
    for (final k in const ['bcv', 'usdt']) {
      final a = _tasaAntes[k], b = numeroDia(tasa[k]);
      if (a != null && a > 0 && b != null && (b - a).abs() / a > 0.2) {
        out.add('La tasa ${k.toUpperCase()} pasa de ${textoTasaDia(a)} a ${textoTasaDia(b)} (más de 20 %). Revisa que no sobre ni falte un cero.');
      }
    }
    return out;
  }

  /// Editar → Revisar, si no hay nada mal escrito. Devuelve el campo con error, o null.
  String? revisar() {
    final e = primerError;
    if (e != null) return e;
    fase = 'revisar';
    _avisar();
    return null;
  }

  void volverAEditar() {
    fase = 'editar';
    _avisar();
  }

  @visibleForTesting
  Map<String, dynamic> cuerpo() {
    String limpio(String? t) {
      final n = numeroDia(t);
      return n == null ? '' : textoDia(n).replaceFirst(',', '.');
    }

    return {
      'vendedores': {for (final k in filas.keys) k: limpio(vendedores[k])},
      'gerentes': conGerentes ? {for (final k in filas.keys) k: limpio(gerentes[k])} : null,
      'observaciones': conObservaciones ? observacionesLimpias : null,
      if (tasaEditable) 'tasa': {'bcv': numeroDia(tasa['bcv'])?.toString() ?? '', 'usdt': numeroDia(tasa['usdt'])?.toString() ?? ''},
    };
  }

  /// Guardar y enviar. Null si quedó; si no, el mensaje.
  Future<String?> guardar() async {
    if (enviando) return null;
    enviando = true;
    _avisar();
    try {
      final r = await api.postJson('/descuentos-dia', cuerpo());
      enviando = false;
      if (r['ok'] == false) {
        _avisar();
        return aTexto(r['msg']).isEmpty ? 'No se pudo guardar.' : aTexto(r['msg']);
      }
      // Lo guardado pasa a ser lo de «antes», para poder seguir editando sin repetir.
      _vendedoresAntes = {for (final k in filas.keys) k: numeroDia(vendedores[k])};
      if (conGerentes) _gerentesAntes = {for (final k in filas.keys) k: numeroDia(gerentes[k])};
      if (tasaEditable) _tasaAntes = {for (final k in const ['bcv', 'usdt']) k: numeroDia(tasa[k])};
      _obsAntes = observacionesLimpias;
      fase = 'listo';
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      return e.sinRed ? 'Sin conexión: no se guardó. Lo que escribiste sigue aquí; vuelve a intentarlo.' : e.mensaje;
    }
  }

  void seguirEditando() {
    _desdeAntes();
    fase = 'editar';
    _avisar();
  }
}
