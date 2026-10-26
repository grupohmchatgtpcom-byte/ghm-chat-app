import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/archivos.dart';
import '../api/avisos_push.dart';
import '../api/fotos.dart';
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
  AppEstado({Api? api, AlmacenToken? almacen, this.local, Archivos? archivos})
      : api = api ?? Api(),
        _almacen = almacen ?? AlmacenSeguro(),
        _archivos = archivos {
    this.api.alPerderSesion = (e) => _salir(e.mensaje);
    // Las fotos de perfil y de grupo se bajan con la misma sesión.
    CacheFotos.api = this.api;
  }

  final Api api;
  final AlmacenToken _almacen;

  /// Los adjuntos bajados al teléfono (fotos, notas de voz, documentos). Las pruebas pasan uno sin disco.
  Archivos? _archivos;
  Archivos get archivos => _archivos ??= Archivos(api)..preparar();

  /// Lo guardado en el teléfono (chats, mensajes, cola). Se borra al salir.
  final AlmacenLocal? local;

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
    // Con el último arranque guardado se entra YA (también sin red) y se pone
    // al día por detrás; si el token ya no vale, `alPerderSesion` saca.
    final guardado = await _arranqueGuardado();
    if (guardado != null) {
      arranque = guardado;
      fase = Fase.lista;
      notifyListeners();
      AvisosPush.instancia.iniciar(api);
      await _cargarArranque(enSegundoPlano: true);
      return;
    }
    await _cargarArranque();
  }

  Future<Arranque?> _arranqueGuardado() async {
    final crudo = await local?.leer('arranque');
    if (crudo == null) return null;
    try {
      final d = jsonDecode(crudo);
      return d is Map<String, dynamic> ? Arranque.fromJson(d) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> reintentar() async {
    fase = Fase.cargando;
    notifyListeners();
    await _cargarArranque();
  }

  Future<void> _cargarArranque({bool enSegundoPlano = false}) async {
    try {
      final j = await api.get('/arranque');
      arranque = Arranque.fromJson(j);
      if (fase != Fase.lista) AvisosPush.instancia.iniciar(api);
      fase = Fase.lista;
      await local?.guardar('arranque', jsonEncode(j));
    } on ApiError catch (e) {
      if (e.sesionPerdida) {
        return; // Ya lo atendió `alPerderSesion`.
      }
      if (enSegundoPlano) {
        return; // Se sigue con lo guardado; el sondeo dirá cuándo vuelve la red.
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
    await AvisosPush.instancia.salir();
    await _almacen.borrar();
    // Un teléfono que cambia de manos no enseña los chats del anterior.
    await local?.borrarTodo();
    await archivos.borrarTodo();
    api.token = null;
    arranque = null;
    avisoSalida = aviso;
    fase = Fase.sinSesion;
    notifyListeners();
  }
}
