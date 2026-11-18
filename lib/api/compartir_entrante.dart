import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import 'accesos_directos.dart';

/// Un archivo que otra app compartió con GHM Chat, ya copiado en la caché de la app (y, si es una foto, achicado a 1600 px
/// por su lado mayor, como los de la galería del chat).
class ArchivoCompartido {
  const ArchivoCompartido({required this.ruta, required this.nombre, required this.mime, this.bytes = 0, this.ancho, this.alto});

  factory ArchivoCompartido.fromMap(Map<dynamic, dynamic> m) {
    final ancho = aInt(m['ancho']);
    final alto = aInt(m['alto']);
    return ArchivoCompartido(
      ruta: aTexto(m['ruta']),
      nombre: aTexto(m['nombre']),
      mime: aTexto(m['mime']).toLowerCase(),
      bytes: aInt(m['bytes']),
      ancho: ancho > 0 ? ancho : null,
      alto: alto > 0 ? alto : null,
    );
  }

  final String ruta;
  final String nombre;
  final String mime;
  final int bytes;
  final int? ancho;
  final int? alto;

  bool get esFoto => mime.startsWith('image/');
  bool get esVideo => mime.startsWith('video/');

  /// Una foto o un video: van a la vista previa, con su pie. Lo demás (un PDF, una canción) va como archivo.
  bool get esFotoOVideo => esFoto || esVideo;
}

/// Lo que otra app compartió con GHM Chat («Compartir» → GHM Chat, 18 nov 2026), tal cual lo cuenta `MainActivity`
/// (`Compartidos.kt`): cuántos archivos llegaron, cuántos van copiados y, al terminar ([listo]), cuáles.
@immutable
class Compartido {
  const Compartido({
    required this.lote,
    this.total = 0,
    this.hechos = 0,
    this.listo = false,
    this.texto = '',
    this.asunto = '',
    this.atajo = '',
    this.archivos = const [],
    this.grandes = const [],
    this.fallidos = 0,
  });

  factory Compartido.fromMap(Map<dynamic, dynamic> m) {
    List<Map<dynamic, dynamic>> lista(Object? v) => v is List ? v.whereType<Map<dynamic, dynamic>>().toList() : const [];
    return Compartido(
      lote: aInt(m['lote']),
      total: aInt(m['total']),
      hechos: aInt(m['hechos']),
      listo: m['listo'] == true,
      texto: aTexto(m['texto']).trim(),
      asunto: aTexto(m['asunto']).trim(),
      atajo: aTexto(m['atajo']),
      archivos: [for (final a in lista(m['archivos'])) ArchivoCompartido.fromMap(a)].where((a) => a.ruta.isNotEmpty).toList(),
      grandes: [for (final g in lista(m['grandes'])) (nombre: aTexto(g['nombre']), bytes: aInt(g['bytes']))],
      fallidos: aInt(m['fallidos']),
    );
  }

  /// El número de este envío (uno nuevo reemplaza al anterior).
  final int lote;

  /// Los archivos que llegaron y cuántos van copiados.
  final int total;
  final int hechos;
  final bool listo;
  final String texto;
  final String asunto;

  /// El chat reciente que se tocó en el «Compartir» de Android (`conv_123`), o vacío.
  final String atajo;
  final List<ArchivoCompartido> archivos;

  /// Los que pasan de 30 MB: no se copiaron (el servidor no los aceptaría).
  final List<({String nombre, int bytes})> grandes;

  /// Los que no se pudieron leer.
  final int fallidos;

  /// El chat del atajo (0 si se eligió GHM Chat sin chat).
  int get convDelAtajo {
    final m = RegExp(r'^conv_(\d+)$').firstMatch(atajo);
    return m == null ? 0 : int.parse(m.group(1)!);
  }

  /// El texto que llegó, con su asunto delante si lo trae y el texto no lo repite (un enlace con su título).
  String get textoCompleto {
    if (asunto.isEmpty || texto.contains(asunto)) return texto;
    return texto.isEmpty ? asunto : '$asunto\n$texto';
  }

  /// No trae nada que mandar (ni archivos, ni texto).
  bool get vacio => total == 0 && textoCompleto.isEmpty;

  List<ArchivoCompartido> get fotosYVideos => [for (final a in archivos) if (a.esFotoOVideo) a];
  List<ArchivoCompartido> get otros => [for (final a in archivos) if (!a.esFotoOVideo) a];

  /// «3 fotos y 1 video», «Un documento», «Un texto»: lo que dice la cabecera de «Compartir con…».
  String get resumen {
    if (!listo && total > 0) return total == 1 ? 'Un archivo' : '$total archivos';
    final fotos = archivos.where((a) => a.esFoto).length;
    final videos = archivos.where((a) => a.esVideo).length;
    final audios = archivos.where((a) => a.mime.startsWith('audio/')).length;
    final docs = archivos.length - fotos - videos - audios;
    String de(int n, String uno, String varios) => n == 1 ? '1 $uno' : '$n $varios';
    final partes = [
      if (fotos > 0) de(fotos, 'foto', 'fotos'),
      if (videos > 0) de(videos, 'video', 'videos'),
      if (audios > 0) de(audios, 'audio', 'audios'),
      if (docs > 0) de(docs, 'documento', 'documentos'),
    ];
    if (partes.isEmpty) return textoCompleto.isNotEmpty ? 'Un texto' : 'Nada que mandar';
    if (partes.length == 1) return partes.first;
    return '${partes.sublist(0, partes.length - 1).join(', ')} y ${partes.last}';
  }
}

/// Lo que llega del «Compartir» de Android (18 nov 2026): `MainActivity` avisa por `ghm.chat/compartir` con cada archivo
/// copiado (`cambio`) y aquí queda el último en [actual]. La pantalla de inicio lo lleva a «Compartir con…» o, con el atajo
/// de un chat, directo a él. También publica los chats recientes como atajos de compartir ([publicarRecientes]).
class CompartirEntrante {
  CompartirEntrante._();

  static final instancia = CompartirEntrante._();

  static const _canal = MethodChannel('ghm.chat/compartir');

  /// El último que llegó, con lo que lleva copiado (null: nada pendiente).
  final actual = ValueNotifier<Compartido?>(null);

  bool _escuchando = false;

  /// Al entrar: lo que abrió la app cerrada y, desde ahí, lo que llegue con ella abierta.
  Future<void> escuchar() async {
    if (!_escuchando) {
      _escuchando = true;
      _canal.setMethodCallHandler((llamada) async {
        if (llamada.method == 'cambio') poner(llamada.arguments);
      });
    }
    try {
      poner(await _canal.invokeMethod<Object?>('estado'));
    } catch (_) {
      // Sin Android (las pruebas, un teléfono viejo): nada que compartir.
    }
  }

  /// Lo que contó Android (o una prueba).
  void poner(Object? datos) {
    if (datos is! Map) return;
    final c = Compartido.fromMap(datos);
    if (c.lote <= 0) return;
    // Un aviso atrasado de un envío anterior no tapa al nuevo.
    final antes = actual.value;
    if (antes != null && antes.lote > c.lote) return;
    actual.value = c;
  }

  /// Espera a que termine de copiarse (null si se canceló o llegó otro antes).
  Future<Compartido?> cuandoEsteListo(int lote) {
    final ya = actual.value;
    if (ya == null || ya.lote != lote) return Future.value(null);
    if (ya.listo) return Future.value(ya);
    final hecho = Completer<Compartido?>();
    void mirar() {
      final c = actual.value;
      if (hecho.isCompleted) return;
      if (c == null || c.lote != lote) {
        actual.removeListener(mirar);
        hecho.complete(null);
      } else if (c.listo) {
        actual.removeListener(mirar);
        hecho.complete(c);
      }
    }

    actual.addListener(mirar);
    return hecho.future;
  }

  /// Ya se usó (o se descartó): Android no lo vuelve a ofrecer.
  Future<void> olvidar(int lote) async {
    if (actual.value?.lote == lote) actual.value = null;
    try {
      await _canal.invokeMethod<void>('olvidar', {'lote': lote});
    } catch (_) {}
  }

  /// «Cancelar» mientras se copia: lo que falta ya no se copia.
  Future<void> cancelar(int lote) async {
    if (actual.value?.lote == lote) actual.value = null;
    try {
      await _canal.invokeMethod<void>('cancelar', {'lote': lote});
    } catch (_) {}
  }

  /// Los chats recientes como atajos del «Compartir» de Android: {conv, titulo, icono (PNG)}. False si Android no los tomó.
  Future<bool> publicarRecientes(List<Map<String, Object?>> chats) async {
    try {
      return await _canal.invokeMethod<bool>('recientes', {'chats': chats}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Al cerrar sesión: un teléfono que cambia de manos no enseña los chats del anterior al compartir.
  Future<void> quitarRecientes() async {
    try {
      await _canal.invokeMethod<void>('quitarRecientes');
    } catch (_) {}
  }
}

/// Los chats del envío rápido (18 nov 2026): los [cuantos] con lo último más reciente, sin los archivados. Son los atajos
/// del «Compartir» de Android y la fila de arriba de «Compartir con…».
List<Conversacion> recientesParaCompartir(Iterable<Conversacion> lista, {int cuantos = 10}) {
  final l = lista.where((c) => c.id > 0 && !c.archivado).toList()
    ..sort((a, b) {
      final fa = a.fechaUltimoMensaje;
      final fb = b.fechaUltimoMensaje;
      if (fa == null && fb == null) return 0;
      if (fa == null) return 1;
      if (fb == null) return -1;
      return fb.compareTo(fa);
    });
  return l.take(cuantos).toList();
}

/// Publica en Android los chats recientes ([recientesParaCompartir]) cuando cambian: al rato de moverse la lista (cada
/// mensaje la mueve) y solo si cambió quién, su nombre o su foto. Los iconos se dibujan aquí, con los de los accesos
/// directos ([AccesosDirectos.iconoDeConversacion]).
class AtajosDeCompartir {
  AtajosDeCompartir({this.espera = const Duration(seconds: 3), Future<bool> Function(List<Map<String, Object?>>)? publicar})
      : _publicar = publicar ?? CompartirEntrante.instancia.publicarRecientes;

  final Duration espera;
  final Future<bool> Function(List<Map<String, Object?>>) _publicar;
  String _firma = '';
  Timer? _reloj;
  bool _cerrado = false;

  static String firmaDe(List<Conversacion> lista) => [for (final c in lista) '${c.id}|${c.titulo}|${c.foto}'].join(';');

  void alCambiar(List<Conversacion> lista) {
    if (_cerrado) return;
    _reloj?.cancel();
    final copia = List.of(lista);
    _reloj = Timer(espera, () => unawaited(publicarYa(copia)));
  }

  @visibleForTesting
  Future<void> publicarYa(List<Conversacion> lista) async {
    final top = recientesParaCompartir(lista);
    final firma = firmaDe(top);
    if (firma == _firma || _cerrado) return;
    _firma = firma;
    final datos = <Map<String, Object?>>[];
    for (final c in top) {
      Uint8List? icono;
      try {
        icono = await AccesosDirectos.iconoDeConversacion(c);
      } catch (_) {
        // Sin icono: Android pone el de la app.
      }
      datos.add({'conv': c.id, 'titulo': c.titulo, if (icono != null) 'icono': icono});
    }
    if (_cerrado) return;
    // Si Android no los tomó (la app de fondo), se reintenta en el próximo cambio.
    if (!await _publicar(datos)) _firma = '';
  }

  void cerrar() {
    _cerrado = true;
    _reloj?.cancel();
  }
}
