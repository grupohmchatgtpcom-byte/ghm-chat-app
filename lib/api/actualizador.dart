import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../config.dart';
import '../modelos/util.dart';
import '../ui/tema.dart';
import 'almacen_local.dart';
import 'api.dart';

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

  String get tamanioLegible => tamanio <= 0 ? '' : '${(tamanio / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// La app se actualiza sola (fase 8 de `docs/PLAN.md`, 22 oct 2026): una vez al día pregunta al servidor qué versión
/// se reparte y, si es más nueva que esta (`buildApp`), ofrece bajarla y abre el instalador de Android. La primera
/// vez Android pide permitir «instalar apps de este origen» para GHM Chat.
class Actualizador {
  Actualizador(this.api, {this.local});

  final Api api;
  final AlmacenLocal? local;

  /// La versión nueva, o null si esta ya es la última (o no se pudo saber).
  Future<VersionPublicada?> buscar() async {
    try {
      final r = await api.get('/version');
      if (!aBool(r['hay'])) return null;
      final v = VersionPublicada.fromJson(r);
      return v.build > buildApp ? v : null;
    } on ApiError {
      return null;
    }
  }

  /// Como mucho una vez al día, solo (al abrir la app).
  Future<VersionPublicada?> buscarSiToca() async {
    final hoy = DateTime.now().toIso8601String().substring(0, 10);
    if (await local?.leer('version_revisada') == hoy) return null;
    final v = await buscar();
    await local?.guardar('version_revisada', hoy);
    return v;
  }

  /// Baja el APK (con su barra) y abre el instalador. Devuelve el motivo si no se pudo, o null.
  Future<String?> instalar(VersionPublicada v, {void Function(double progreso)? alProgreso}) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/ghm-chat-${v.version}.apk');
      if (await f.exists()) await f.delete();
      await api.descargar('$apiBase/descargar', f, alProgreso: alProgreso, tamanio: v.tamanio);
      if (v.tamanio > 0 && await f.length() != v.tamanio) {
        await f.delete();
        return 'La descarga llegó incompleta. Inténtalo de nuevo.';
      }
      final r = await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
      if (r.type == ResultType.done) return null;
      return r.type == ResultType.permissionDenied
          ? 'Android no dejó instalarla: permite «Instalar apps desconocidas» para GHM Chat en los ajustes y vuelve a intentar.'
          : (r.message.isEmpty ? 'No se pudo abrir el instalador.' : r.message);
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}: no se pudo bajar la versión nueva.' : e.mensaje;
    } catch (_) {
      return 'No se pudo bajar la versión nueva.';
    }
  }
}

/// El aviso «Hay una versión nueva» con lo que trae; «Actualizar» la baja con su barra y abre el instalador.
Future<void> ofrecerActualizacion(BuildContext context, Actualizador a, VersionPublicada v) async {
  final progreso = ValueNotifier<double?>(null);
  String? error;
  await showDialog<void>(
    context: context,
    barrierDismissible: !v.obligatoria,
    builder: (d) => StatefulBuilder(
      builder: (context, repintar) => AlertDialog(
        title: Text('GHM Chat ${v.version}'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progreso,
          builder: (context, p, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v.obligatoria ? 'Hay que actualizar la app para seguir usándola.' : 'Hay una versión nueva de la app.',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: tinta)),
              if (v.notas.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(v.notas, style: const TextStyle(color: tinta2, height: 1.35)),
              ],
              if (v.tamanioLegible.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Pesa ${v.tamanioLegible}.', style: const TextStyle(fontSize: 12.5, color: gris)),
              ],
              if (p != null) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(value: p > 0 && p < 1 ? p : null, color: azulPrimario, backgroundColor: borde),
                const SizedBox(height: 6),
                Text(p >= 1 ? 'Abriendo el instalador…' : 'Bajando… ${(p * 100).round()} %', style: const TextStyle(fontSize: 12.5, color: gris)),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(color: Color(0xFFB91C1C))),
              ],
            ],
          ),
        ),
        actions: [
          if (!v.obligatoria) TextButton(onPressed: progreso.value == null ? () => Navigator.pop(d) : null, child: const Text('Después')),
          FilledButton(
            onPressed: progreso.value != null
                ? null
                : () async {
                    progreso.value = 0;
                    repintar(() => error = null);
                    final e = await a.instalar(v, alProgreso: (x) => progreso.value = x);
                    if (e != null) {
                      progreso.value = null;
                      repintar(() => error = e);
                    } else if (d.mounted) {
                      Navigator.pop(d);
                    }
                  },
            child: const Text('Actualizar'),
          ),
        ],
      ),
    ),
  );
  progreso.dispose();
}
