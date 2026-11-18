import 'dart:async';

import 'package:chat_ghm/api/medios_telefono.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:flutter/painting.dart';
import 'package:just_audio/just_audio.dart';

/// Un reproductor de mentira: dice qué se le pidió (que nada suene con la hoja cerrada o en otra pestaña).
class ReproductorFalso implements AudioPlayer {
  final pedidos = <String>[];
  final _estado = StreamController<PlayerState>.broadcast();

  @override
  Stream<PlayerState> get playerStateStream => _estado.stream;

  @override
  Future<void> stop() async => pedidos.add('stop');

  @override
  Future<Duration?> setFilePath(String filePath, {Duration? initialPosition, bool preload = true, dynamic tag}) async {
    pedidos.add('setFilePath $filePath');
    return null;
  }

  @override
  Future<void> play() async => pedidos.add('play');

  @override
  Future<void> pause() async => pedidos.add('pause');

  @override
  Future<void> dispose() async {
    pedidos.add('dispose');
    await _estado.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// La galería y la música de un teléfono de mentira (14 nov 2026, 📎 como Telegram).
class MediosFalsos implements FuenteDeMedios {
  PermisoMedios permisoFotos = PermisoMedios.todo;
  PermisoMedios permisoMusica = PermisoMedios.todo;
  List<MedioTelefono> fotos = [];
  List<MedioTelefono> canciones = [];
  List<MedioTelefono> lorecientes = [];

  /// Para ver las filas grises mientras «carga» la música.
  Completer<List<MedioTelefono>>? esperaMusica;
  final pedidos = <String>[];

  /// Lo que tarda en prepararse o en leerse un archivo (Glide achicando, Android 10 copiando): mientras no se complete,
  /// `paraEnviar` y `original` esperan.
  Completer<void>? esperaArchivos;

  /// Los que ya no se pueden leer del teléfono (se borraron después de cargar la lista).
  final ilegibles = <String>{};

  /// Lo que contesta Android la próxima vez que se pide el permiso (si no, el de siempre).
  PermisoMedios? respuestaAlPedir;

  @override
  Future<PermisoMedios> permiso({required bool audio, bool pedir = true}) async {
    pedidos.add('permiso ${audio ? 'audio' : 'fotos'}${pedir ? '' : ' sin pedir'}');
    final r = pedir ? respuestaAlPedir : null;
    if (r != null) {
      if (audio) {
        permisoMusica = r;
      } else {
        permisoFotos = r;
      }
    }
    return audio ? permisoMusica : permisoFotos;
  }

  /// Los álbumes que dice el teléfono (si no, la Galería con [fotos] y una Cámara vacía).
  List<AlbumTelefono>? listaDeAlbumes;

  /// Lo de cada álbum por su id (el de todo lleva [fotos]).
  final porAlbum = <String, List<MedioTelefono>>{};

  List<MedioTelefono> _de(AlbumTelefono a) => a.esTodo ? fotos : (porAlbum[a.id] ?? const <MedioTelefono>[]);

  @override
  Future<List<AlbumTelefono>> albumes() async =>
      listaDeAlbumes ??
      [
        AlbumTelefono(id: 'todo', nombre: 'Galería', cuantos: fotos.length, esTodo: true),
        const AlbumTelefono(id: 'cam', nombre: 'Cámara', cuantos: 0),
      ];

  @override
  Future<List<AlbumTelefono>> conPortadas(List<AlbumTelefono> albumes) async =>
      ordenarAlbumes([for (final a in albumes) a.conPortada(_de(a).firstOrNull)]);

  @override
  Future<List<MedioTelefono>> pagina(AlbumTelefono album, int pagina, int tamanio) async =>
      _de(album).skip(pagina * tamanio).take(tamanio).toList();

  @override
  Future<List<MedioTelefono>> musica() => esperaMusica?.future ?? Future.value(canciones);

  @override
  Future<List<MedioTelefono>> recientes(int cuantos) async => lorecientes.take(cuantos).toList();

  @override
  ImageProvider? miniatura(MedioTelefono m, {int lado = 240}) => null;

  @override
  Future<ArchivoListo?> original(MedioTelefono m) async {
    pedidos.add('original ${m.id}');
    await esperaArchivos?.future;
    if (ilegibles.contains(m.id)) return null;
    return (ruta: '/telefono/${m.nombre}', nombre: m.nombre, mime: m.mime);
  }

  @override
  Future<ArchivoListo?> paraEnviar(MedioTelefono m) async {
    pedidos.add('paraEnviar ${m.id}');
    await esperaArchivos?.future;
    if (ilegibles.contains(m.id)) return null;
    return m.esVideo
        ? (ruta: '/telefono/${m.nombre}', nombre: m.nombre, mime: m.mime)
        : (ruta: '/cache/${m.titulo}_1600.jpg', nombre: '${m.titulo}.jpg', mime: 'image/jpeg');
  }

  @override
  Future<int> tamanio(MedioTelefono m) async => 55400;

  @override
  Future<void> elegirMas() async => pedidos.add('elegirMas');

  @override
  Future<void> abrirAjustes() async => pedidos.add('ajustes');
}

/// Los selectores del sistema de mentira: dicen qué se pidió y devuelven [devolver].
class SelectoresFalsos extends SelectoresDelSistema {
  List<ArchivoListo> devolver = const [];
  final pedidos = <String>[];

  @override
  Future<List<ArchivoListo>> fotosYVideos() async {
    pedidos.add('fotosYVideos');
    return devolver;
  }

  @override
  Future<List<ArchivoListo>> fotosOriginales() async {
    pedidos.add('fotosOriginales');
    return devolver;
  }

  @override
  Future<List<ArchivoListo>> archivos() async {
    pedidos.add('archivos');
    return devolver;
  }

  @override
  Future<List<ArchivoListo>> audios() async {
    pedidos.add('audios');
    return devolver;
  }
}

/// Un GPS de mentira: el permiso que se diga y sus posiciones. (La ubicación en tiempo real no lo usa: la manda el servicio
/// de Android, y en las pruebas, `MotorFalso`.)
class UbicadorFalso implements Ubicador {
  PermisoUbicacion permisoDevuelto = PermisoUbicacion.concedido;
  Posicion? ultima;
  Posicion? ahora;
  final pedidos = <String>[];

  @override
  Future<PermisoUbicacion> permiso({bool pedir = true}) async {
    pedidos.add(pedir ? 'permiso' : 'permiso sin pedir');
    return permisoDevuelto;
  }

  @override
  Future<Posicion?> ultimaConocida() async => ultima;

  @override
  Future<Posicion?> actual() async => ahora;

  @override
  Future<void> abrirAjustes() async => pedidos.add('ajustes');

  @override
  Future<void> abrirAjustesDelGps() async => pedidos.add('ajustes del gps');
}

class GeoFalso implements Geocodificador {
  String respuesta = 'Av. Bolívar, Maturín, Monagas';
  final pedidas = <(double, double)>[];

  @override
  Future<String> direccion(double lat, double lng) async {
    pedidas.add((lat, lng));
    return respuesta;
  }
}

MedioTelefono foto(String id, {DateTime? fecha}) =>
    MedioTelefono(id: id, tipo: TipoMedio.imagen, nombre: 'IMG_$id.jpg', fecha: fecha ?? DateTime(2026, 11, 14, 9), ancho: 4000, alto: 3000, mime: 'image/jpeg');

MedioTelefono video(String id, {int segundos = 18}) => MedioTelefono(
    id: id, tipo: TipoMedio.video, nombre: 'VID_$id.mp4', fecha: DateTime(2026, 11, 13), duracion: Duration(seconds: segundos), mime: 'video/mp4');

MedioTelefono cancion(String id, String titulo, {String carpeta = 'Music', int segundos = 189}) => MedioTelefono(
    id: id, tipo: TipoMedio.audio, nombre: '$titulo.mp3', fecha: DateTime(2026, 11, 10), duracion: Duration(seconds: segundos), carpeta: carpeta, mime: 'audio/mpeg');

/// Deja correr lo pendiente (las respuestas de la API de mentira y lo que viene detrás).
Future<void> drenar() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
