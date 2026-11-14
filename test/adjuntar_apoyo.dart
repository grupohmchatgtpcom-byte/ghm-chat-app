import 'dart:async';

import 'package:chat_ghm/api/medios_telefono.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:flutter/painting.dart';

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

  @override
  Future<PermisoMedios> permiso({required bool audio, bool pedir = true}) async {
    pedidos.add('permiso ${audio ? 'audio' : 'fotos'}${pedir ? '' : ' sin pedir'}');
    return audio ? permisoMusica : permisoFotos;
  }

  @override
  Future<List<AlbumTelefono>> albumes() async => [
        AlbumTelefono(id: 'todo', nombre: 'Galería', cuantos: fotos.length, esTodo: true),
        const AlbumTelefono(id: 'cam', nombre: 'Cámara', cuantos: 0),
      ];

  @override
  Future<List<MedioTelefono>> pagina(AlbumTelefono album, int pagina, int tamanio) async =>
      album.esTodo ? fotos.skip(pagina * tamanio).take(tamanio).toList() : const [];

  @override
  Future<List<MedioTelefono>> musica() => esperaMusica?.future ?? Future.value(canciones);

  @override
  Future<List<MedioTelefono>> recientes(int cuantos) async => lorecientes.take(cuantos).toList();

  @override
  ImageProvider? miniatura(MedioTelefono m, {int lado = 240}) => null;

  @override
  Future<ArchivoListo?> original(MedioTelefono m) async => (ruta: '/telefono/${m.nombre}', nombre: m.nombre, mime: m.mime);

  @override
  Future<ArchivoListo?> paraEnviar(MedioTelefono m) async {
    pedidos.add('paraEnviar ${m.id}');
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

/// Un GPS de mentira: el permiso que se diga, sus posiciones y el chorro de [gps].
class UbicadorFalso implements Ubicador {
  PermisoUbicacion permisoDevuelto = PermisoUbicacion.concedido;
  Posicion? ultima;
  Posicion? ahora;
  final gps = StreamController<Posicion>.broadcast();
  final avisos = <AvisoFijo?>[];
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
  Stream<Posicion> seguir({AvisoFijo? aviso}) {
    avisos.add(aviso);
    return gps.stream;
  }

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
