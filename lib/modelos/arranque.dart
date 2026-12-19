import 'package:flutter/material.dart';

import 'cuentas.dart';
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
    this.enviarArchivos = true,
    this.gestionarGrupos = false,
    this.gestionaAsistencia = false,
    this.puedeAuditoriaPrevia = false,
    this.puedeVerAuditoriaPrevia = false,
    required this.herramientasPropias,
    required this.tiempoReal,
    required this.horaServidor,
    required this.zona,
    this.puedeCambiarCuenta = false,
    this.suplantadaPor,
    this.capacidades = const [],
    this.tecno = const InfoTecno(),
  });

  factory Arranque.fromJson(Map<String, dynamic> j) {
    final usuario = aMapa(j['usuario']);
    final permisos = aMapa(j['permisos']);
    final servidor = aMapa(j['servidor']);
    final tr = j['tiempo_real'];
    final cuenta = aMapa(j['cuenta']);
    final por = aMapa(cuenta['suplantada_por']);
    return Arranque(
      usuarioId: aInt(usuario['id']),
      username: aTexto(usuario['username']),
      nombre: aTexto(usuario['nombre']).isNotEmpty ? aTexto(usuario['nombre']) : aTexto(usuario['username']),
      perfil: aMapa(j['perfil']),
      admin: aBool(permisos['admin']),
      administrar: aBool(permisos['administrar']),
      crearGrupo: aBool(permisos['crear_grupo']),
      crearPrivado: aBool(permisos['crear_privado']),
      // Un servidor de antes del 22 oct no lo manda: se ofrece y, si el rol no puede, el servidor lo dice.
      enviarArchivos: permisos.containsKey('enviar_archivos') ? aBool(permisos['enviar_archivos']) : true,
      gestionarGrupos: aBool(permisos['gestionar_grupos']),
      gestionaAsistencia: aBool(permisos['gestiona_asistencia']),
      puedeAuditoriaPrevia: aBool(permisos['puede_auditoria_previa']),
      puedeVerAuditoriaPrevia: aBool(permisos['puede_ver_auditoria_previa']),
      herramientasPropias: (j['herramientas_propias'] is List)
          ? (j['herramientas_propias'] as List).map(aTexto).where((s) => s.isNotEmpty).toList()
          : const <String>[],
      tiempoReal: tr is Map<String, dynamic> ? tr : null,
      horaServidor: DateTime.tryParse(aTexto(servidor['ahora'])),
      zona: aTexto(servidor['zona']),
      puedeCambiarCuenta: aBool(cuenta['puede_cambiar']),
      suplantadaPor: aInt(por['id']) > 0 ? UsuarioDeCuenta.fromJson(por) : null,
      capacidades: servidor['capacidades'] is List
          ? (servidor['capacidades'] as List).map(aTexto).where((s) => s.isNotEmpty).toList()
          : const <String>[],
      tecno: InfoTecno.fromJson(aMapa(j['tecno'])),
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

  /// Fotos, videos, documentos y notas de voz (`chat.send_media`, `user_puede('chat', 'enviar_archivos')`).
  final bool enviarArchivos;

  /// Agregar y retirar miembros de cualquier grupo (`chat.manage_group`).
  final bool gestionarGrupos;

  /// «Revisar en Asistencias» en la ficha del aviso de retraso o ausencia (`PermisosDeGestion::puedeEntrar`).
  final bool gestionaAsistencia;

  /// «Auditoría previa» de fichas y soportes del chat (19 dic 2026).
  final bool puedeAuditoriaPrevia;
  final bool puedeVerAuditoriaPrevia;
  final List<String> herramientasPropias;

  /// Canal y eventos de Ably; null si el servidor no tiene tiempo real.
  final Map<String, dynamic>? tiempoReal;
  final DateTime? horaServidor;
  final String zona;

  /// Entrar en la cuenta de otro (26 oct 2026): solo el Admin del negocio y desde SU cuenta (`cuenta.puede_cambiar`).
  final bool puedeCambiarCuenta;

  /// Con la sesión dentro de otra cuenta: el Admin que entró. Null en la cuenta propia.
  final UsuarioDeCuenta? suplantadaPor;

  /// Lo que el servidor ya sabe atender y la app no puede adivinar (`servidor.capacidades`, 14 nov 2026), p. ej.
  /// `ubicacion`: los mensajes `tipo: ubicacion` y la ubicación en tiempo real. Un servidor de antes no la manda: vacía.
  final List<String> capacidades;
  final InfoTecno tecno;

  bool puede(String capacidad) => capacidades.contains(capacidad);
  bool get esVendedorTecno => tecno.esVendedor;
  bool get puedePanelTecno => tecno.puedePanel;
  bool get ocultarSistema => tecno.ocultarSistema;

  String get iniciales {
    final i = aTexto(perfil['iniciales']);
    return i.isNotEmpty ? i : inicialesDe(nombre);
  }

  Color? get color => aColor(perfil['color']);

  /// La foto propia (la del usuario del sistema), o vacía.
  String get foto => aTexto(perfil['foto']);

  String get cargo {
    final c = aTexto(perfil['cargo']);
    return c.isNotEmpty ? c : aTexto(perfil['rol']);
  }
}

/// Estado de acceso al Portal Exclusivo de Vendedores TECNOGHM devuelto en `arranque`.
class InfoTecno {
  const InfoTecno({
    this.esVendedor = false,
    this.puedePanel = false,
    this.ocultarSistema = false,
    this.ventas = false,
    this.comisiones = false,
    this.catalogo = false,
    this.estadisticas = false,
  });

  factory InfoTecno.fromJson(Map<String, dynamic> j) {
    final sec = aMapa(j['secciones']);
    return InfoTecno(
      esVendedor: aBool(j['es_vendedor']),
      puedePanel: aBool(j['puede_panel']),
      ocultarSistema: aBool(j['ocultar_sistema']),
      ventas: aBool(sec['ventas']),
      comisiones: aBool(sec['comisiones']),
      catalogo: aBool(sec['catalogo']),
      estadisticas: aBool(sec['estadisticas']),
    );
  }

  final bool esVendedor;
  final bool puedePanel;
  final bool ocultarSistema;
  final bool ventas;
  final bool comisiones;
  final bool catalogo;
  final bool estadisticas;
}
