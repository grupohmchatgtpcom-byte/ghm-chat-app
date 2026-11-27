import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/util.dart';

/// Un cumpleaños o un aniversario en la empresa de HOY (`App\Chat\Celebraciones` del servidor).
class Celebracion {
  Celebracion.desde(Map<String, dynamic> j)
      : tipo = aTexto(j['tipo']),
        colaboradorId = aInt(j['colaborador_id']),
        nombre = aTexto(j['nombre']),
        cargo = aTexto(j['cargo']),
        anos = aInt(j['anos']),
        usuarioId = aInt(j['usuario_id']),
        foto = aTexto(j['foto']);

  /// `cumpleanos` o `aniversario`.
  final String tipo;
  final int colaboradorId;
  final String nombre;
  final String cargo;

  /// Del aniversario, los años en la empresa (la edad no viene).
  final int anos;

  /// Su usuario del sistema (0 si no tiene): con él se abre su chat para felicitarlo.
  final int usuarioId;
  final String foto;

  bool get esCumpleanos => tipo == 'cumpleanos';
  String get clave => '$tipo:$colaboradorId';

  /// «Cumpleaños» o «3 años en la empresa».
  String get motivo => esCumpleanos ? 'Cumpleaños' : '$anos ${anos == 1 ? 'año' : 'años'} en la empresa';
}

/// El saludo de cumpleaños propio (`mi_cumpleanos` en `GET /celebraciones`, `App\Chat\Cumpleanos::paraApp`).
class MiCumpleanos {
  MiCumpleanos.desde(Map<String, dynamic> j)
      : uid = aInt(j['uid']),
        nombre = aTexto(j['nombre']).trim(),
        anio = aInt(j['anio']) > 0 ? aInt(j['anio']) : DateTime.now().year,
        titulo = _tituloDe(j),
        mensaje = aTexto(j['mensaje']).trim().isNotEmpty
            ? aTexto(j['mensaje']).trim()
            : 'Muy feliz cumpleaños te desea Grupo GHM. Gracias por todo lo que brindas a esta empresa, el equipo de GHM te desea un Feliz Cumpleaños.',
        prueba = aBool(j['prueba']);

  final int uid;
  final String nombre;
  final int anio;
  final String titulo;
  final String mensaje;
  final bool prueba;

  String get claveVisto => 'u${uid}_cumpleanos_saludo_$anio';

  static String _tituloDe(Map<String, dynamic> j) {
    final t = aTexto(j['titulo']).trim();
    if (t.isNotEmpty) return t;
    final n = aTexto(j['nombre']).trim();
    return n.isNotEmpty ? '¡Feliz Cumpleaños, $n!' : '¡Feliz Cumpleaños!';
  }
}

/// La tarjeta de arriba de la lista de chats (29 oct 2026, como la de cumpleaños de Telegram): quién cumple años o
/// celebra su aniversario en la empresa hoy. Se pide al entrar y al refrescar la lista; con la X se cierra hasta el día
/// siguiente (lo cerrado se guarda en el teléfono con su fecha, la del servidor). Sin la ruta en el servidor (404) o sin
/// red, no hay tarjeta.
class CelebracionesEstado extends ChangeNotifier {
  CelebracionesEstado(this.api, {this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  List<Celebracion> lista = const [];
  MiCumpleanos? miCumpleanos;
  bool _pendienteSaludoCumple = false;
  bool _saludadoEnSesion = false;

  /// El día que dijo el servidor («2026-10-29»).
  String fecha = '';
  Set<String> _cerradas = {};
  bool _cerrado = false;

  String get _clave => 'u${miId}_celebraciones_cerradas';

  /// Las que se enseñan: las de hoy que no se cerraron.
  List<Celebracion> get visibles => [for (final c in lista) if (!_cerradas.contains(c.clave)) c];

  Future<void> cargar() async {
    try {
      final r = await api.get('/celebraciones');
      if (r['ok'] != true || _cerrado) return;
      fecha = aTexto(r['fecha']);
      lista = [for (final m in aListaDeMapas(r['celebraciones'])) Celebracion.desde(m)].where((c) => c.nombre.isNotEmpty).toList();
      _cerradas = await _leerCerradas();
      final rawCumple = r['mi_cumpleanos'];
      if (rawCumple is Map && aMapa(rawCumple).isNotEmpty) {
        final mc = MiCumpleanos.desde(aMapa(rawCumple));
        miCumpleanos = mc;
        if (mc.prueba) {
          _pendienteSaludoCumple = !_saludadoEnSesion;
        } else {
          final ya = (await local?.leer(mc.claveVisto)) == '1';
          _pendienteSaludoCumple = !ya && !_saludadoEnSesion;
        }
      } else {
        miCumpleanos = null;
        _pendienteSaludoCumple = false;
      }
      if (!_cerrado) notifyListeners();
    } catch (_) {
      // Sin tarjeta: un servidor sin la ruta, o sin red. La próxima vez que se refresque la lista.
    }
  }

  /// Toma una sola vez el saludo de cumpleaños pendiente para mostrarlo al entrar (persiste por usuario y año).
  MiCumpleanos? tomarSaludoCumpleanos() {
    if (!_pendienteSaludoCumple || miCumpleanos == null) return null;
    _pendienteSaludoCumple = false;
    _saludadoEnSesion = true;
    final mc = miCumpleanos!;
    if (!mc.prueba) {
      unawaited(_guardarCumpleVisto(mc.claveVisto));
    }
    return mc;
  }

  Future<void> _guardarCumpleVisto(String clave) async {
    try {
      await local?.guardar(clave, '1');
    } catch (_) {}
  }

  /// La X: fuera las de hoy, hasta mañana.
  void cerrar() {
    _cerradas = {..._cerradas, for (final c in lista) c.clave};
    notifyListeners();
    unawaited(_guardarCerradas());
  }

  Future<Set<String>> _leerCerradas() async {
    try {
      final crudo = await local?.leer(_clave);
      final d = crudo == null ? null : jsonDecode(crudo);
      // Lo cerrado vale solo el día en que se cerró.
      final cerradas = d is Map ? d['cerradas'] : null;
      if (d is Map && aTexto(d['fecha']) == fecha && cerradas is List) return {for (final x in cerradas) aTexto(x)};
    } catch (_) {}
    return {};
  }

  Future<void> _guardarCerradas() async {
    try {
      await local?.guardar(_clave, jsonEncode({'fecha': fecha, 'cerradas': _cerradas.toList()}));
    } catch (_) {}
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}
