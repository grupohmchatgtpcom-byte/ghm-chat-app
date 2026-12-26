import 'dart:io';

import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'novedades.dart';

/// Una versión publicada en el servidor (`GET version`, `App\ChatApp\Version`).
class VersionPublicada {
  VersionPublicada({required this.version, required this.build, required this.notas, required this.obligatoria, required this.tamanio});

  factory VersionPublicada.fromJson(Map<String, dynamic> j) => VersionPublicada(
        version: aTexto(j['version']),
        build: aInt(j['build']),
        notas: aTexto(j['notas']),
        obligatoria: aBool(j['obligatoria']),
        tamanio: aInt(j['tamanio']),
      );

  final String version;
  final int build;
  final String notas;
  final bool obligatoria;
  final int tamanio;

  /// Lo nuevo, una por línea de las notas («🧾 Título — texto», como lo deja `tools/publicar.py`).
  List<Novedad> get novedades => Novedad.deNotas(notas);

  String get tamanioLegible => tamanio <= 0 ? '' : '${(tamanio / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// La app se actualiza sola, como Xuper (fase 8 de `docs/PLAN.md`; 23 oct 2026): al abrirla y al volver a ella
/// pregunta al servidor qué versión se reparte y, si es más nueva que esta (`buildApp`), saca su tarjeta
/// (`ui/tarjeta_version.dart`): la baja con su barra y abre el instalador de Android. La primera vez Android pide
/// permitir «Instalar apps desconocidas» para GHM Chat; la tarjeta lo explica y abre ese ajuste.
///
/// Solo se instala encima si el APK nuevo está firmado con la MISMA clave que el instalado (la definitiva de los
/// secretos de GitHub, `README.md`): por eso `tools/publicar.py` no publica uno firmado con la de depuración.
class Actualizador {
  Actualizador(this.api, {this.local});

  final Api api;
  final AlmacenLocal? local;

  /// «Más tarde»: no se vuelve a sacar la tarjeta de esa versión hasta que pase esto (la obligatoria, siempre).
  static const aplazo = Duration(hours: 3);

  /// Al volver a la app, no se pregunta al servidor más seguido que esto.
  static const entreConsultas = Duration(minutes: 30);

  static const _canal = MethodChannel('ghm.chat/instalar');

  String? _abiCache;

  /// Arquitectura principal del dispositivo (p. ej. `arm64-v8a`) para descargar APK dividido por ABI.
  Future<String> abi() async {
    if (_abiCache != null) return _abiCache!;
    try {
      final raw = await _canal.invokeMethod<String>('abi');
      _abiCache = (raw ?? '').trim();
    } catch (_) {
      _abiCache = '';
    }
    return _abiCache!;
  }

  /// La versión nueva, o null si esta ya es la última (o no se pudo saber).
  Future<VersionPublicada?> buscar() async {
    try {
      final a = await abi();
      final r = await api.get('/version', query: a.isNotEmpty ? {'abi': a} : null);
      if (!aBool(r['hay'])) return null;
      final v = VersionPublicada.fromJson(r);
      return v.build > buildApp ? v : null;
    } on ApiError {
      return null;
    }
  }

  /// La que hay que ofrecer ahora: la nueva, salvo que se haya aplazado hace menos de [aplazo].
  Future<VersionPublicada?> paraOfrecer({DateTime? ahora}) async {
    final v = await buscar();
    if (v == null || v.obligatoria) return v;
    final a = (await local?.leer('version_aplazada') ?? '').split('|');
    final cuando = a.length == 2 ? DateTime.tryParse(a[1]) : null;
    if (a.first == '${v.build}' && cuando != null && (ahora ?? DateTime.now()).difference(cuando) < aplazo) return null;
    return v;
  }

  Future<void> aplazar(VersionPublicada v, {DateTime? ahora}) async =>
      local?.guardar('version_aplazada', '${v.build}|${(ahora ?? DateTime.now()).toIso8601String()}');

  /// Si Android ya deja a GHM Chat instalar apps (desde Android 8 se pide una vez, por app).
  Future<bool> puedeInstalar() async {
    try {
      return await _canal.invokeMethod<bool>('puede') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// El ajuste «Instalar apps desconocidas» de GHM Chat.
  Future<void> abrirAjustesInstalar() async {
    try {
      await _canal.invokeMethod<void>('ajustes');
    } catch (_) {}
  }

  /// El APK ya bajado de [v], si sigue en el teléfono y entero.
  Future<File?> yaBajado(VersionPublicada v) async {
    final f = await _archivo(v);
    return await f.exists() && (v.tamanio <= 0 || await f.length() == v.tamanio) ? f : null;
  }

  Future<File> _archivo(VersionPublicada v) async => File('${(await getTemporaryDirectory()).path}/ghm-chat-${v.version}-${v.build}.apk');

  /// Cuántas veces se reintenta sola una descarga cortada, siguiendo desde donde iba.
  static const reintentos = 6;

  /// Baja el APK (con su barra) y abre el instalador. Devuelve el motivo si no se pudo, o null.
  ///
  /// Si la red se corta, sigue SOLA desde lo ya bajado (`Range`), hasta [reintentos] veces; lo bajado se queda en el
  /// teléfono, así que tocar «Reintentar» (o volver a la app) también sigue desde ahí. Mientras baja, la pantalla no se
  /// apaga: apagada, Android corta la red de la app y la descarga se caía (24 oct 2026).
  Future<String?> instalar(VersionPublicada v, {void Function(double progreso)? alProgreso, Duration espera = const Duration(seconds: 3)}) async {
    await pantallaEncendida(true);
    try {
      var f = await yaBajado(v);
      if (f == null) {
        f = await _archivo(v);
        if (await f.exists()) await f.delete();
        final a = await abi();
        final urlDescarga = a.isNotEmpty ? '$apiBase/descargar?abi=${Uri.encodeQueryComponent(a)}' : '$apiBase/descargar';
        var maxProgreso = 0.0;
        void reportarProgreso(double p) {
          final acotado = p.clamp(0.0, 1.0);
          if (acotado < maxProgreso) return;
          maxProgreso = acotado;
          alProgreso?.call(maxProgreso);
        }

        for (var intento = 1;; intento++) {
          try {
            await api.descargar(urlDescarga, f, alProgreso: reportarProgreso, tamanio: v.tamanio, continuar: true);
            break;
          } on ApiError catch (e) {
            if (!e.sinRed || intento >= reintentos) rethrow;
            await Future<void>.delayed(espera);
          }
        }
        if (v.tamanio > 0 && await f.length() != v.tamanio) {
          await f.delete();
          return 'La descarga llegó incompleta. Inténtalo de nuevo.';
        }
      }
      alProgreso?.call(1);
      return await abrirInstalador(f);
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}: la descarga se cortó. Lo bajado se guardó: «Reintentar» sigue desde ahí.' : e.mensaje;
    } catch (_) {
      return 'No se pudo bajar la versión nueva.';
    } finally {
      await pantallaEncendida(false);
    }
  }

  /// Que la pantalla no se apague (mientras baja la versión nueva). En las pruebas no hay Android: no hace nada.
  Future<void> pantallaEncendida(bool si) async {
    try {
      await _canal.invokeMethod<void>('pantalla', {'encendida': si});
    } catch (_) {}
  }

  /// El instalador de Android con el APK bajado. Devuelve el motivo si no se abrió, o null.
  Future<String?> abrirInstalador(File f) async {
    final r = await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
    if (r.type == ResultType.done) return null;
    return r.type == ResultType.permissionDenied
        ? 'Android no dejó instalarla: permite «Instalar apps desconocidas» para GHM Chat y vuelve a intentarlo.'
        : (r.message.isEmpty ? 'No se pudo abrir el instalador.' : r.message);
  }
}
