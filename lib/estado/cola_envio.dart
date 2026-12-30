import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';

/// Lo escrito (un texto o un contacto compartido) o mandado (una foto, una nota de voz, un video o un documento) sin
/// red, guardado en el teléfono hasta que sale.
class Pendiente {
  Pendiente({
    required this.conv,
    required this.contenido,
    required this.clienteUuid,
    this.respondeA,
    required this.fecha,
    this.tipo = 'texto',
    this.archivo,
  });

  factory Pendiente.fromJson(Map<String, dynamic> j) {
    final a = j['archivo'];
    final archivo = a is Map<String, dynamic> ? EnvioArchivo.fromJson(a) : null;
    return Pendiente(
      conv: aInt(j['conv']),
      contenido: aTexto(j['contenido']),
      clienteUuid: aTexto(j['cliente_uuid']),
      respondeA: j['responde_a'] == null ? null : aInt(j['responde_a']),
      fecha: aFecha(j['fecha']) ?? DateTime.now(),
      // La ubicación (14 nov 2026) solo se pone en la cola con un servidor que ya la conoce.
      tipo: archivo != null ? archivo.tipo : (const ['contacto', 'ubicacion'].contains(aTexto(j['tipo'])) ? aTexto(j['tipo']) : 'texto'),
      archivo: archivo,
    );
  }

  final int conv;

  /// El texto, el JSON del contacto o, en un archivo, su pie.
  final String contenido;
  final String clienteUuid;
  final int? respondeA;
  final DateTime fecha;

  /// `texto`, `contacto` o `ubicacion` (los que acepta `ajax/enviar`) o, en un archivo, el que será (`imagen`, `audio`…).
  final String tipo;

  /// El archivo y lo que lleva su subida (29 oct 2026), con la ruta de SU COPIA en la carpeta de la cola. Null en un
  /// texto.
  final EnvioArchivo? archivo;

  Map<String, dynamic> toJson() => {
        'conv': conv,
        'contenido': contenido,
        'cliente_uuid': clienteUuid,
        'responde_a': respondeA,
        'fecha': fecha.toIso8601String(),
        'tipo': tipo,
        if (archivo != null) 'archivo': archivo!.toJson(),
      };
}

/// La cola de envío, como la de la web (`cliente_uuid`, IndexedDB): lo que se
/// escribió sin red queda guardado en el teléfono y sale solo cuando vuelve
/// la señal, aunque se haya cerrado el chat o la app. El `cliente_uuid` hace
/// que un reintento no duplique el mensaje en el servidor.
///
/// Desde el 29 oct 2026 también los archivos: antes una foto o una nota de voz sin señal quedaba en rojo con
/// «Reintentar», solo en la memoria del chat abierto, y al salir de él (o al cerrarse la app) se perdía. Su copia va a
/// una carpeta de la app que Android no vacía (la caché, donde la deja la cámara o la grabadora, sí), y la subida lleva
/// la misma clave, que `ajax_upload.php` acepta para no duplicar.
class ColaEnvio {
  ColaEnvio(this.api, this.local, this.miId);

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  final List<Pendiente> pendientes = [];
  bool _cargada = false;
  bool _vaciando = false;

  String get _clave => 'u${miId}_cola';

  /// Notificador global para que la insignia central de `GestorColasOffline` reaccione en 0 ms a mensajes en cola.
  static final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  static final Map<int, int> _conteoPorUsuario = {};

  static int cantidadEnMemoria(int uid) => uid <= 0 ? 0 : (_conteoPorUsuario[uid] ?? 0);

  void _notificarConteo() {
    if (miId > 0) _conteoPorUsuario[miId] = pendientes.length;
    cambios.value++;
  }

  /// Dónde van las copias de los archivos (en las pruebas, una temporal).
  @visibleForTesting
  static Directory? carpetaDePrueba;
  static Directory? _dir;

  static Future<Directory> carpetaArchivos() async {
    final d = _dir ??= carpetaDePrueba ?? Directory('${(await getApplicationSupportDirectory()).path}/cola_archivos');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  @visibleForTesting
  static void olvidarCarpeta() {
    _dir = null;
    _conteoPorUsuario.clear();
  }

  Future<void> cargar() async {
    if (_cargada) return;
    _cargada = true;
    final crudo = await local?.leer(_clave);
    if (crudo == null) {
      if (miId > 0) _conteoPorUsuario[miId] = 0;
      return;
    }
    try {
      final d = jsonDecode(crudo);
      if (d is List) {
        pendientes
          ..clear()
          ..addAll(d
              .whereType<Map<String, dynamic>>()
              .map(Pendiente.fromJson)
              .where((p) => p.conv > 0 && (p.contenido.isNotEmpty || p.archivo != null)));
      }
    } catch (_) {}
    _notificarConteo();
    unawaited(_limpiar());
  }

  List<Pendiente> deConversacion(int conv) => pendientes.where((p) => p.conv == conv).toList();

  bool contiene(String clienteUuid) => pendientes.any((p) => p.clienteUuid == clienteUuid);

  Future<void> agregar(Pendiente p) async {
    if (contiene(p.clienteUuid)) return;
    pendientes.add(p);
    await _guardar();
    _notificarConteo();
  }

  /// Varios de una vez, guardando la cola una sola vez (200 fotos que se quedaron por subir al cerrar el chat).
  Future<void> agregarVarios(List<Pendiente> lista) async {
    var alguno = false;
    for (final p in lista) {
      if (contiene(p.clienteUuid)) continue;
      pendientes.add(p);
      alguno = true;
    }
    if (alguno) {
      await _guardar();
      _notificarConteo();
    }
  }

  Future<void> quitar(String clienteUuid) async {
    pendientes.removeWhere((p) => p.clienteUuid == clienteUuid);
    await _guardar();
    _notificarConteo();
  }

  /// Copia el archivo [ruta] a la carpeta de la cola y devuelve la ruta de la copia. Lanza si ya no está.
  static Future<String> copiarArchivo(String ruta, String clienteUuid, String extension) async {
    final dir = await carpetaArchivos();
    final destino = '${dir.path}/$clienteUuid${extension.isEmpty ? '' : '.$extension'}';
    if (ruta != destino) await File(ruta).copy(destino);
    return destino;
  }

  /// Manda lo pendiente, en orden. Se para al primer «sin red» (lo demás
  /// tampoco saldría). Un rechazo del servidor (sin acceso, borrado…) se saca
  /// de la cola y se avisa: reintentarlo no lo arreglaría.
  Future<void> vaciar({
    void Function(Pendiente p, Mensaje real)? alEnviar,
    void Function(Pendiente p, String error)? alRechazar,
  }) async {
    if (_vaciando || pendientes.isEmpty) return;
    _vaciando = true;
    try {
      for (final p in List<Pendiente>.of(pendientes)) {
        try {
          final real = p.archivo == null ? await _mandarTexto(p) : await _subirArchivo(p, p.archivo!);
          await quitar(p.clienteUuid);
          alEnviar?.call(p, real);
        } on ApiError catch (e) {
          if (e.sinRed || e.status >= 500 || e.status == 429) break;
          await quitar(p.clienteUuid);
          alRechazar?.call(p, e.mensaje);
        }
      }
    } finally {
      _vaciando = false;
    }
  }

  Future<Mensaje> _mandarTexto(Pendiente p) async {
    final r = await api.post('/ajax/enviar', {
      'conversacion_id': '${p.conv}',
      'tipo': p.tipo,
      'contenido': p.contenido,
      'cliente_uuid': p.clienteUuid,
      if (p.respondeA != null) 'responde_a': '${p.respondeA}',
    });
    return Mensaje.fromJson(aMapa(r['mensaje']));
  }

  /// Los mismos campos que la subida del chat abierto (`ConversacionEstado`), con su clave. El archivo que se ve en la
  /// burbuja es la copia de la cola.
  Future<Mensaje> _subirArchivo(Pendiente p, EnvioArchivo a) async {
    final r = await api.subir(
      '/ajax/upload',
      campos: camposDeSubida(conv: p.conv, envio: a, clienteUuid: p.clienteUuid, respondeA: p.respondeA),
      archivo: File(a.ruta),
      nombre: a.nombre,
    );
    final real = Mensaje.fromJson(aMapa(r['mensaje']));
    return real.copiaCon(adjunto: real.adjunto?.conRutaLocal(a.ruta));
  }

  /// Borra las copias que ya no esperan en la cola, pasados dos días (mientras tanto la burbuja ya enviada sigue
  /// enseñando la suya sin bajarla).
  Future<void> _limpiar() async {
    try {
      final dir = await carpetaArchivos();
      final enCola = {for (final p in pendientes) if (p.archivo != null) p.archivo!.ruta};
      final antes = DateTime.now().subtract(const Duration(days: 2));
      await for (final f in dir.list()) {
        if (f is File && !enCola.contains(f.path) && (await f.lastModified()).isBefore(antes)) await f.delete();
      }
    } catch (_) {}
  }

  Future<void> _guardar() async {
    final l = local;
    if (l != null) await l.guardar(_clave, jsonEncode(pendientes.map((p) => p.toJson()).toList()));
  }
}

/// Los campos de `ajax/upload`, los del `FormData` de la web (`conversacion_id`, `contenido` —el pie—, `responde_a` y,
/// en una nota de voz, `nota_voz=1`, `duracion_ms` y `onda`), más la clave del teléfono para no duplicar al reintentar.
/// Y `como_documento=1` (14 nov 2026): el archivo tal cual, como documento, aunque sea una foto (sin achicarla). Y
/// `como_audio=1` (14 nov 2026, 📎 → «Música»): audio aunque `finfo` diga `video/mp4`, y también FLAC, AMR y 3GP.
Map<String, String> camposDeSubida({required int conv, required EnvioArchivo envio, required String clienteUuid, int? respondeA}) => {
      'conversacion_id': '$conv',
      'contenido': envio.pie.trim(),
      'cliente_uuid': clienteUuid,
      if (respondeA != null) 'responde_a': '$respondeA',
      if (envio.notaDeVoz) 'nota_voz': '1',
      if (envio.notaDeVoz && envio.duracionMs != null) 'duracion_ms': '${envio.duracionMs}',
      if (envio.notaDeVoz && (envio.onda ?? '').isNotEmpty) 'onda': envio.onda!,
      if (envio.comoDocumento && !envio.notaDeVoz) 'como_documento': '1',
      if (envio.comoAudio && !envio.notaDeVoz && !envio.comoDocumento) 'como_audio': '1',
    };
