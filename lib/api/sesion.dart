import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Dónde vive el token del teléfono. Es una interfaz para que las pruebas no
/// necesiten el almacén seguro de Android.
abstract class AlmacenToken {
  Future<String?> leer();
  Future<void> guardar(String token);
  Future<void> borrar();

  /// La cuenta en la que entró el Admin (JSON con SU token), aparte del token del teléfono. null la borra.
  Future<String?> leerCuenta();
  Future<void> guardarCuenta(String? datos);
}

/// El almacén seguro de Android: el token va cifrado con una llave del propio
/// teléfono, y desinstalar la app lo borra.
class AlmacenSeguro implements AlmacenToken {
  static const _clave = 'token_chat';

  final _almacen = const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  @override
  Future<String?> leer() => _almacen.read(key: _clave);

  @override
  Future<void> guardar(String token) => _almacen.write(key: _clave, value: token);

  @override
  Future<void> borrar() => _almacen.delete(key: _clave);

  static const _claveCuenta = 'cuenta_suplantada';

  @override
  Future<String?> leerCuenta() => _almacen.read(key: _claveCuenta);

  @override
  Future<void> guardarCuenta(String? datos) =>
      datos == null ? _almacen.delete(key: _claveCuenta) : _almacen.write(key: _claveCuenta, value: datos);
}

/// Marca y modelo del teléfono («samsung SM-A515F»), para que el
/// administrador lo reconozca en Usuarios › Dispositivos. Lo da `MainActivity`.
Future<String> modeloDelTelefono() async {
  try {
    final m = await const MethodChannel('ghm.chat/dispositivo').invokeMethod<String>('modelo');
    return (m == null || m.trim().isEmpty) ? 'Android' : m.trim();
  } catch (_) {
    return 'Android';
  }
}
