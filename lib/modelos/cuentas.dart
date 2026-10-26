import 'util.dart';

/// Una persona del negocio en la que el Admin puede entrar (`GET cuentas/usuarios`, 26 oct 2026). [puede] en falso
/// llega con su [motivo] (sin chat, sin acceso): se enseña apagada en vez de esconderla.
class UsuarioDeCuenta {
  const UsuarioDeCuenta({
    required this.id,
    required this.nombre,
    this.username = '',
    this.foto = '',
    this.rol = '',
    this.puede = true,
    this.motivo = '',
  });

  factory UsuarioDeCuenta.fromJson(Map<String, dynamic> j) => UsuarioDeCuenta(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']).trim().isNotEmpty ? aTexto(j['nombre']).trim() : aTexto(j['username']),
        username: aTexto(j['username']),
        foto: aTexto(j['foto']),
        rol: aTexto(j['rol']),
        puede: j['puede'] == null || aBool(j['puede']),
        motivo: aTexto(j['motivo']),
      );

  final int id;
  final String nombre;
  final String username;

  /// La ruta pública de su foto («/uploads/…»), o vacía.
  final String foto;
  final String rol;
  final bool puede;
  final String motivo;

  Map<String, dynamic> toJson() => {'id': id, 'nombre': nombre, 'username': username, 'foto': foto, 'rol': rol};
}

/// La lista de `cuentas/usuarios`: hasta 40 por búsqueda y si hay más.
class ListaDeCuentas {
  const ListaDeCuentas({required this.usuarios, required this.hayMas});

  factory ListaDeCuentas.fromJson(Map<String, dynamic> j) => ListaDeCuentas(
        usuarios: [
          for (final u in (j['usuarios'] is List ? j['usuarios'] as List : const []))
            if (u is Map<String, dynamic>) UsuarioDeCuenta.fromJson(u),
        ].where((u) => u.id > 0).toList(),
        hayMas: aBool(j['hay_mas']),
      );

  final List<UsuarioDeCuenta> usuarios;
  final bool hayMas;
}

/// La cuenta en la que está el Admin ahora mismo, con SU token (`POST cuentas/entrar`). Se guarda cifrada junto al
/// token del teléfono: al abrir la app se vuelve a ella.
class CuentaSuplantada {
  const CuentaSuplantada({required this.token, required this.usuario, required this.dispositivoId, this.desde});

  factory CuentaSuplantada.fromJson(Map<String, dynamic> j) => CuentaSuplantada(
        token: aTexto(j['token']),
        usuario: UsuarioDeCuenta.fromJson(aMapa(j['usuario'])),
        dispositivoId: aInt(j['dispositivo_id']),
        desde: DateTime.tryParse(aTexto(j['desde'])),
      );

  final String token;
  final UsuarioDeCuenta usuario;
  final int dispositivoId;
  final DateTime? desde;

  bool get valida => token.isNotEmpty && usuario.id > 0;

  Map<String, dynamic> toJson() => {
        'token': token,
        'usuario': usuario.toJson(),
        'dispositivo_id': dispositivoId,
        if (desde != null) 'desde': desde!.toIso8601String(),
      };
}
