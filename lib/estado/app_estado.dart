import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../api/sesion.dart';
import '../config.dart';
import '../modelos/arranque.dart';

/// En qué está la app: comprobando el token guardado, sin teléfono vinculado,
/// sin red al arrancar, o lista para chatear.
enum Fase { cargando, sinSesion, sinRed, lista }

/// Lo que respondió el servidor al intentar vincular.
class ResultadoVinculo {
  const ResultadoVinculo.bien()
      : ok = true,
        error = null,
        motivo = null;
  const ResultadoVinculo.mal(this.error, this.motivo) : ok = false;

  final bool ok;
  final String? error;

  /// `requiere_enlace` = la cuenta exige el enlace de «Teléfono».
  final String? motivo;
}

/// La sesión de la app: el token del teléfono y el arranque (quién es y qué
/// puede hacer). Cuando el servidor dice que el token ya no vale, vuelve a la
/// pantalla de vincular con el motivo.
class AppEstado extends ChangeNotifier {
  AppEstado({Api? api, AlmacenToken? almacen})
      : api = api ?? Api(),
        _almacen = almacen ?? AlmacenSeguro() {
    this.api.alPerderSesion = (e) => _salir(e.mensaje);
  }

  final Api api;
  final AlmacenToken _almacen;

  Fase fase = Fase.cargando;
  Arranque? arranque;

  /// Por qué se volvió a la pantalla de vincular (desvinculado, caducado…).
  String? avisoSalida;

  /// Al abrir: con token guardado, pide el arranque; sin él, a vincular.
  Future<void> iniciar() async {
    final token = await _almacen.leer();
    if (token == null || token.isEmpty) {
      fase = Fase.sinSesion;
      notifyListeners();
      return;
    }
    api.token = token;
    await _cargarArranque();
  }

  Future<void> reintentar() async {
    fase = Fase.cargando;
    notifyListeners();
    await _cargarArranque();
  }

  Future<void> _cargarArranque() async {
    try {
      arranque = Arranque.fromJson(await api.get('/arranque'));
      fase = Fase.lista;
    } on ApiError catch (e) {
      if (e.sesionPerdida) {
        return; // Ya lo atendió `alPerderSesion`.
      }
      // Sin red (o el servidor caído): el token se queda; se reintenta.
      fase = e.sinRed || e.status >= 500 ? Fase.sinRed : Fase.sinSesion;
      avisoSalida = e.sinRed || e.status >= 500 ? null : e.mensaje;
    }
    notifyListeners();
  }

  /// Usuario y contraseña (y el enlace de «Teléfono» si la cuenta lo exige).
  Future<ResultadoVinculo> vincular(String usuario, String contrasena, {String? enlace, String? modelo}) async {
    try {
      final r = await api.post('/vincular', {
        'usuario': usuario.trim(),
        'contrasena': contrasena,
        'modelo': modelo ?? await modeloDelTelefono(),
        'version_app': versionApp,
        if (enlace != null && enlace.trim().isNotEmpty) 'enlace': enlace.trim(),
      });
      final token = r['token'];
      if (token is! String || token.isEmpty) {
        return const ResultadoVinculo.mal('El servidor no devolvió el token. Inténtalo de nuevo.', null);
      }
      await _almacen.guardar(token);
      api.token = token;
      avisoSalida = null;
      await _cargarArranque();
      return const ResultadoVinculo.bien();
    } on ApiError catch (e) {
      return ResultadoVinculo.mal(e.mensaje, e.motivo);
    }
  }

  /// Cerrar sesión en este teléfono: el servidor revoca el token.
  Future<void> cerrarSesion() async {
    try {
      await api.post('/desvincular');
    } catch (_) {
      // Sin red, igual sale: el token caduca solo a los 90 días sin uso.
    }
    await _salir(null);
  }

  Future<void> _salir(String? aviso) async {
    await _almacen.borrar();
    api.token = null;
    arranque = null;
    avisoSalida = aviso;
    fase = Fase.sinSesion;
    notifyListeners();
  }
}
