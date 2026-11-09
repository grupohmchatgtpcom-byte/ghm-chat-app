import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Check-in diario» del vehículo, del ⊞ (app 0.9.14, 31 oct 2026), la herramienta del chat web
// (`chat/checkin_diario`): elegir el carro, UNA pregunta por pantalla con sus opciones grandes (y su foto si la lleva),
// revisar y enviar. Guarda con `CheckinDiarioController::guardar` → `App\Vehiculos\Diario\CheckinDiario::registrar` por
// `checkin-diario` con el token, que vuelve a mirar cada pregunta (obligatoria, una de las opciones, un número, la
// foto). La ficha sale en el chat desde donde se abrió si ese chat tiene la herramienta.
//
// Desde la 0.9.31 (9 nov 2026, el «Control diario de vehículo»), cada carro trae `aviso_hoy` y el inicio, `motivos` y
// `hoy`: al carro que no se le pudo hacer se le pone un aviso, que alguien aprueba (`control_diario.dart`).

/// Una pregunta de la plantilla (`CheckinDiario::preguntas`).
class PreguntaCheckin {
  PreguntaCheckin.fromJson(Map<String, dynamic> j)
      : id = aInt(j['id']),
        texto = aTexto(j['texto']),
        tipo = aTexto(j['tipo']).isEmpty ? 'texto' : aTexto(j['tipo']),
        opciones = [for (final o in aListaDeMapas(j['opciones'])) (t: aTexto(o['t']), mal: aBool(o['mal']))],
        conFoto = aBool(j['con_foto']),
        obligatoria = aBool(j['obligatoria']);

  final int id;
  final String texto;

  /// opciones | texto | numero | solo_foto
  final String tipo;
  final List<({String t, bool mal})> opciones;
  final bool conFoto;
  final bool obligatoria;

  bool get soloFoto => tipo == 'solo_foto';
}

class CheckinDiarioEstado extends ChangeNotifier {
  CheckinDiarioEstado(this.api, {this.conv = 0});

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí si ese chat tiene la herramienta.
  final int conv;

  bool cargando = false;
  String? error;
  List<Map<String, dynamic>> vehiculos = const [];
  List<PreguntaCheckin> preguntas = const [];
  int bytes = 5000000;

  /// El control diario (0.9.31): el servidor manda `motivos` y la fecha de hoy (la de Caracas).
  bool conControl = false;
  List<String> motivos = const [];
  String hoy = '';

  /// 0 = elegir el carro; 1..N = cada pregunta; N+1 = revisar.
  int paso = 0;
  Map<String, dynamic>? vehiculo;
  final respuestas = <int, String>{};
  final fotos = <int, File>{};
  String observacion = '';

  bool enviando = false;
  Map<String, dynamic>? enviado;
  String mensaje = '';

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  int get pasoRevisar => preguntas.length + 1;
  PreguntaCheckin? get pregunta => paso >= 1 && paso <= preguntas.length ? preguntas[paso - 1] : null;

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('/checkin-diario/inicio', query: {'conv': '$conv'}));
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    vehiculos = aListaDeMapas(r['vehiculos']);
    preguntas = aListaDeMapas(r['preguntas']).map(PreguntaCheckin.fromJson).where((p) => p.id > 0).toList();
    bytes = aInt(r['bytes']) > 0 ? aInt(r['bytes']) : 5000000;
    conControl = r.containsKey('motivos');
    motivos = r['motivos'] is List ? [for (final x in r['motivos'] as List) aTexto(x)].where((x) => x.isNotEmpty).toList() : const [];
    hoy = aTexto(r['hoy']);
  }

  /// El aviso de hoy de un carro que sigue valiendo: por aprobar o aprobado. Uno rechazado es como si no hubiera.
  String avisoVivo(Map<String, dynamic> v) {
    final a = v['aviso_hoy'] is Map ? aMapa(v['aviso_hoy']) : null;
    final e = aTexto(a?['estado']);
    return e == 'pendiente' || e == 'aprobado' ? e : '';
  }

  /// Los carros a los que se les puede poner el aviso hoy: sin chequeo y sin aviso vivo.
  List<Map<String, dynamic>> get sinHacerHoy => [
        for (final v in vehiculos)
          if (v['hoy'] is! Map && avisoVivo(v).isEmpty) v,
      ];

  /// El domingo no lleva control: el servidor rechaza el aviso.
  bool get esDomingo => DateTime.tryParse(hoy)?.weekday == DateTime.sunday;

  /// «⚠ No se le pudo hacer a un carro».
  bool get ofreceAviso => conControl && !esDomingo && sinHacerHoy.isNotEmpty;

  void elegirVehiculo(Map<String, dynamic> v) {
    vehiculo = v;
    paso = preguntas.isEmpty ? pasoRevisar : 1;
    _avisar();
  }

  /// La opción marcada que es un problema (sale en rojo y cuenta como alerta).
  bool esMala(PreguntaCheckin p) {
    final r = respuestas[p.id];
    return r != null && p.opciones.any((o) => o.t == r && o.mal);
  }

  int get alertas => preguntas.where(esMala).length;

  /// Lo que falta en una pregunta para seguir (lo que mira el servidor), o null.
  String? faltaEn(PreguntaCheckin p) {
    final r = (respuestas[p.id] ?? '').trim();
    if (!p.soloFoto && r.isEmpty && p.obligatoria) return p.tipo == 'opciones' ? 'Elige una opción.' : 'Escribe la respuesta.';
    if (p.tipo == 'numero' && r.isNotEmpty && double.tryParse(r.replaceAll(' ', '').replaceAll(',', '.')) == null) return 'Es un número.';
    if (p.tipo == 'texto' && r.length > 500) return 'Hasta 500 letras.';
    if (p.conFoto && fotos[p.id] == null) return 'Falta la foto.';
    return null;
  }

  void responder(PreguntaCheckin p, String valor) {
    respuestas[p.id] = valor;
    _avisar();
  }

  void ponerFoto(PreguntaCheckin p, File? f) {
    if (f == null) {
      fotos.remove(p.id);
    } else {
      fotos[p.id] = f;
    }
    _avisar();
  }

  /// Seguir: a la siguiente pregunta o a revisar. Devuelve lo que falta, o null si pasó.
  String? siguiente() {
    final p = pregunta;
    if (p != null) {
      final f = faltaEn(p);
      if (f != null) return f;
    }
    if (paso < pasoRevisar) paso++;
    _avisar();
    return null;
  }

  /// Atrás: a la pregunta anterior, o al carro. False si ya está en el carro (se sale).
  bool atras() {
    if (paso <= 0 || enviado != null) return false;
    paso--;
    _avisar();
    return true;
  }

  void irA(int p) {
    paso = p.clamp(0, pasoRevisar);
    _avisar();
  }

  /// Enviar. Null si quedó; si no, el mensaje (y vuelve a la pregunta que lo pide).
  Future<String?> enviar() async {
    final v = vehiculo;
    if (v == null || enviando) return null;
    for (var i = 0; i < preguntas.length; i++) {
      final f = faltaEn(preguntas[i]);
      if (f != null) {
        paso = i + 1;
        _avisar();
        return '«${preguntas[i].texto}»: $f';
      }
    }
    enviando = true;
    _avisar();
    try {
      final r = await api.enviarConArchivos(
        '/checkin-diario',
        campos: {
          'vehiculo_id': '${aInt(v['id'])}',
          'conv': '$conv',
          'respuestas': jsonEncode({for (final p in preguntas) if (!p.soloFoto && (respuestas[p.id] ?? '').trim().isNotEmpty) '${p.id}': respuestas[p.id]!.trim()}),
          'observacion': observacion.trim(),
        },
        archivos: [
          for (final e in fotos.entries)
            if (preguntas.any((p) => p.id == e.key)) (campo: 'fotos[${e.key}]', archivo: e.value, nombre: 'p${e.key}.jpg', tipo: 'image/jpeg'),
        ],
      );
      enviando = false;
      if (r['ok'] == false) return _fallo(r);
      enviado = r;
      mensaje = aTexto(r['msg']).isEmpty ? 'Check-in guardado.' : aTexto(r['msg']);
      _avisar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      if (e.sinRed) {
        _avisar();
        return 'Sin conexión: no se envió. Lo respondido sigue aquí; vuelve a intentarlo.';
      }
      return _fallo({'msg': e.mensaje, ...?e.cuerpo});
    }
  }

  /// El error del servidor: si dice qué pregunta (`pregunta`), se reabre esa.
  String _fallo(Map<String, dynamic> r) {
    final id = aInt(r['pregunta']);
    final i = preguntas.indexWhere((p) => p.id == id);
    if (i >= 0) paso = i + 1;
    _avisar();
    final m = aTexto(r['msg']);
    return m.isEmpty ? 'No se pudo enviar el check-in.' : m;
  }

  void cerrar() => _cerrado = true;
}
