import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Lo que el teléfono guarda para abrir al instante y sin red: la lista de
/// chats, los últimos mensajes de cada uno y la cola de envío. Cada clave es
/// un archivo JSON. Es una interfaz para que las pruebas usen la memoria.
///
/// Todo va con el id del usuario en la clave, y se borra entero al cerrar
/// sesión: un teléfono que cambia de manos no enseña los chats del anterior.
abstract class AlmacenLocal {
  Future<String?> leer(String clave);
  Future<void> guardar(String clave, String valor);
  Future<void> borrarTodo();
}

/// En archivos de la carpeta privada de la app (nadie más la lee).
class AlmacenEnArchivos implements AlmacenLocal {
  Directory? _carpeta;

  Future<Directory> _dir() async {
    final d = _carpeta ??= Directory('${(await getApplicationSupportDirectory()).path}/chat_local');
    if (!await d.exists()) {
      await d.create(recursive: true);
    }
    return d;
  }

  /// Las claves son nuestras (`u35_lista`), pero por si acaso: solo letras, números y _.
  String _nombre(String clave) => '${clave.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}.json';

  @override
  Future<String?> leer(String clave) async {
    try {
      final f = File('${(await _dir()).path}/${_nombre(clave)}');
      return await f.exists() ? await f.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> guardar(String clave, String valor) async {
    try {
      final dir = await _dir();
      // Primero a un temporal y luego se renombra: un corte a medias no deja un JSON roto.
      final tmp = File('${dir.path}/${_nombre(clave)}.tmp');
      await tmp.writeAsString(valor, flush: true);
      await tmp.rename('${dir.path}/${_nombre(clave)}');
    } catch (_) {
      // Guardar es un extra: si falla, la app sigue con lo de la red.
    }
  }

  /// Borra una entrada puntual del almacén (para limpiar caché vieja por LRU).
  Future<void> borrar(String clave) async {
    try {
      final f = File('${(await _dir()).path}/${_nombre(clave)}');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  @override
  Future<void> borrarTodo() async {
    try {
      final d = await _dir();
      if (await d.exists()) await d.delete(recursive: true);
      _carpeta = null;
    } catch (_) {}
  }
}

/// En memoria: para las pruebas, y por si el teléfono no deja escribir.
class AlmacenEnMemoria implements AlmacenLocal {
  final datos = <String, String>{};

  @override
  Future<String?> leer(String clave) async => datos[clave];

  @override
  Future<void> guardar(String clave, String valor) async => datos[clave] = valor;

  /// Borra una entrada puntual del almacén en memoria.
  Future<void> borrar(String clave) async => datos.remove(clave);

  @override
  Future<void> borrarTodo() async => datos.clear();
}
