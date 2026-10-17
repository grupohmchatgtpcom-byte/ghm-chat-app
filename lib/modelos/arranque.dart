import 'package:flutter/material.dart';

import 'util.dart';

/// Lo que devuelve `GET arranque`: quién es, qué le deja hacer su rol y cómo
/// escuchar el tiempo real. Es lo que la web lleva escrito en su página.
class Arranque {
  Arranque({
    required this.usuarioId,
    required this.username,
    required this.nombre,
    required this.perfil,
    required this.admin,
    required this.administrar,
    required this.crearGrupo,
    required this.crearPrivado,
    required this.herramientasPropias,
    required this.tiempoReal,
    required this.horaServidor,
    required this.zona,
  });

  factory Arranque.fromJson(Map<String, dynamic> j) {
    final usuario = aMapa(j['usuario']);
    final permisos = aMapa(j['permisos']);
    final servidor = aMapa(j['servidor']);
    final tr = j['tiempo_real'];
    return Arranque(
      usuarioId: aInt(usuario['id']),
      username: aTexto(usuario['username']),
      nombre: aTexto(usuario['nombre']).isNotEmpty ? aTexto(usuario['nombre']) : aTexto(usuario['username']),
      perfil: aMapa(j['perfil']),
      admin: aBool(permisos['admin']),
      administrar: aBool(permisos['administrar']),
      crearGrupo: aBool(permisos['crear_grupo']),
      crearPrivado: aBool(permisos['crear_privado']),
      herramientasPropias: (j['herramientas_propias'] is List)
          ? (j['herramientas_propias'] as List).map(aTexto).where((s) => s.isNotEmpty).toList()
          : const <String>[],
      tiempoReal: tr is Map<String, dynamic> ? tr : null,
      horaServidor: DateTime.tryParse(aTexto(servidor['ahora'])),
      zona: aTexto(servidor['zona']),
    );
  }

  final int usuarioId;
  final String username;
  final String nombre;

  /// `MiPerfil::de` del sistema: nombre, iniciales, color, cargo, cédula…
  final Map<String, dynamic> perfil;

  final bool admin;

  /// Borrar mensajes y gestionar grupos (`puedeAdmin` en la web).
  final bool administrar;
  final bool crearGrupo;
  final bool crearPrivado;
  final List<String> herramientasPropias;

  /// Canal y eventos de Ably; null si el servidor no tiene tiempo real.
  final Map<String, dynamic>? tiempoReal;
  final DateTime? horaServidor;
  final String zona;

  String get iniciales {
    final i = aTexto(perfil['iniciales']);
    return i.isNotEmpty ? i : inicialesDe(nombre);
  }

  Color? get color => aColor(perfil['color']);

  String get cargo {
    final c = aTexto(perfil['cargo']);
    return c.isNotEmpty ? c : aTexto(perfil['rol']);
  }

}
