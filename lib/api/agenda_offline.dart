import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'notebook_offline.dart';

/// Paleta semántica de un tema personalizable de «Mi agenda».
class TemaAgenda {
  const TemaAgenda({
    required this.clave,
    required this.nombre,
    required this.fondo,
    required this.superficie,
    required this.superficie2,
    required this.tinta,
    required this.tinta2,
    required this.borde,
    required this.acento,
    required this.acentoTinta,
    required this.acentoSuave,
    required this.pastillaActiva,
    required this.pastillaActivaTinta,
    this.esOscuro = false,
  });

  final String clave;
  final String nombre;
  final Color fondo;
  final Color superficie;
  final Color superficie2;
  final Color tinta;
  final Color tinta2;
  final Color borde;
  final Color acento;
  final Color acentoTinta;
  final Color acentoSuave;
  final Color pastillaActiva;
  final Color pastillaActivaTinta;
  final bool esOscuro;

  static const arena = TemaAgenda(
    clave: 'arena',
    nombre: 'Arena Editorial',
    fondo: Color(0xFFF6F3EC),
    superficie: Color(0xFFFFFFFF),
    superficie2: Color(0xFFEDE8DD),
    tinta: Color(0xFF18181B),
    tinta2: Color(0xFF525049),
    borde: Color(0xFFDFD9CC),
    acento: Color(0xFFC85A32),
    acentoTinta: Color(0xFFFFFFFF),
    acentoSuave: Color(0xFFFDE8DF),
    pastillaActiva: Color(0xFF18181B),
    pastillaActivaTinta: Color(0xFFFFFFFF),
  );

  static const lavanda = TemaAgenda(
    clave: 'lavanda',
    nombre: 'Lavanda Studio',
    fondo: Color(0xFFF5F3FF),
    superficie: Color(0xFFFFFFFF),
    superficie2: Color(0xFFEBE6FF),
    tinta: Color(0xFF1E1B4B),
    tinta2: Color(0xFF4C467A),
    borde: Color(0xFFDDD6FE),
    acento: Color(0xFF6D28D9),
    acentoTinta: Color(0xFFFFFFFF),
    acentoSuave: Color(0xFFEDE9FE),
    pastillaActiva: Color(0xFF1E1B4B),
    pastillaActivaTinta: Color(0xFFFFFFFF),
  );

  static const marino = TemaAgenda(
    clave: 'marino',
    nombre: 'Azul Marino GHM',
    fondo: Color(0xFFF3F6FB),
    superficie: Color(0xFFFFFFFF),
    superficie2: Color(0xFFE4EBF5),
    tinta: Color(0xFF0F172A),
    tinta2: Color(0xFF475569),
    borde: Color(0xFFD5DFEC),
    acento: Color(0xFF1D4ED8),
    acentoTinta: Color(0xFFFFFFFF),
    acentoSuave: Color(0xFFDBEAFE),
    pastillaActiva: Color(0xFF0F172A),
    pastillaActivaTinta: Color(0xFFFFFFFF),
  );

  static const salvia = TemaAgenda(
    clave: 'salvia',
    nombre: 'Bosque Salvia',
    fondo: Color(0xFFF2F7F4),
    superficie: Color(0xFFFFFFFF),
    superficie2: Color(0xFFE2EDE6),
    tinta: Color(0xFF14261C),
    tinta2: Color(0xFF3F594A),
    borde: Color(0xFFCFE0D5),
    acento: Color(0xFF15803D),
    acentoTinta: Color(0xFFFFFFFF),
    acentoSuave: Color(0xFFDCFCE7),
    pastillaActiva: Color(0xFF14261C),
    pastillaActivaTinta: Color(0xFFFFFFFF),
  );

  static const cuarzo = TemaAgenda(
    clave: 'cuarzo',
    nombre: 'Rosa Cuarzo',
    fondo: Color(0xFFFDF4F5),
    superficie: Color(0xFFFFFFFF),
    superficie2: Color(0xFFF8E4E7),
    tinta: Color(0xFF29151A),
    tinta2: Color(0xFF68424B),
    borde: Color(0xFFF0D0D6),
    acento: Color(0xFFBE123C),
    acentoTinta: Color(0xFFFFFFFF),
    acentoSuave: Color(0xFFFFE4E6),
    pastillaActiva: Color(0xFF29151A),
    pastillaActivaTinta: Color(0xFFFFFFFF),
  );

  static const obsidiana = TemaAgenda(
    clave: 'obsidiana',
    nombre: 'Noche Obsidiana',
    fondo: Color(0xFF111318),
    superficie: Color(0xFF1B1F27),
    superficie2: Color(0xFF252A35),
    tinta: Color(0xFFF8FAFC),
    tinta2: Color(0xFFCBD5E1),
    borde: Color(0xFF2E3543),
    acento: Color(0xFFF59E0B),
    acentoTinta: Color(0xFF111318),
    acentoSuave: Color(0x33F59E0B),
    pastillaActiva: Color(0xFFF8FAFC),
    pastillaActivaTinta: Color(0xFF111318),
    esOscuro: true,
  );

  static const todos = <TemaAgenda>[arena, lavanda, marino, salvia, cuarzo, obsidiana];

  static TemaAgenda deClave(String clave, {bool brilloOscuroSistema = false}) {
    if (clave == 'obsidiana') return obsidiana;
    final base = todos.where((t) => t.clave == clave).firstOrNull ?? arena;
    if (!brilloOscuroSistema) return base;
    // En modo oscuro del sistema mantiene el acento elegido sobre superficies oscuras elevadas (HIG Dark Mode).
    return TemaAgenda(
      clave: base.clave,
      nombre: base.nombre,
      fondo: const Color(0xFF111318),
      superficie: const Color(0xFF1B1F27),
      superficie2: const Color(0xFF252A35),
      tinta: const Color(0xFFF8FAFC),
      tinta2: const Color(0xFFCBD5E1),
      borde: const Color(0xFF2E3543),
      acento: base.acento,
      acentoTinta: Colors.white,
      acentoSuave: base.acento.withValues(alpha: 0.22),
      pastillaActiva: const Color(0xFFF8FAFC),
      pastillaActivaTinta: const Color(0xFF111318),
      esOscuro: true,
    );
  }
}

/// Colores semánticos de cada tarjeta de actividad (contraste >= 4.5:1).
class TonoTarjetaAgenda {
  const TonoTarjetaAgenda({
    required this.clave,
    required this.nombre,
    required this.fondo,
    required this.tinta,
    required this.subtinta,
    required this.pastilla,
  });

  final String clave;
  final String nombre;
  final Color fondo;
  final Color tinta;
  final Color subtinta;
  final Color pastilla;

  static const todos = <TonoTarjetaAgenda>[
    TonoTarjetaAgenda(
      clave: 'terracota',
      nombre: 'Terracota',
      fondo: Color(0xFFC85A32),
      tinta: Color(0xFFFFFFFF),
      subtinta: Color(0xFFFFEDD5),
      pastilla: Color(0x2EFFFFFF),
    ),
    TonoTarjetaAgenda(
      clave: 'salvia',
      nombre: 'Salvia',
      fondo: Color(0xFF3B6E52),
      tinta: Color(0xFFFFFFFF),
      subtinta: Color(0xFFDCFCE7),
      pastilla: Color(0x2EFFFFFF),
    ),
    TonoTarjetaAgenda(
      clave: 'lavanda',
      nombre: 'Lavanda',
      fondo: Color(0xFF5B4BC4),
      tinta: Color(0xFFFFFFFF),
      subtinta: Color(0xFFEDE9FE),
      pastilla: Color(0x2EFFFFFF),
    ),
    TonoTarjetaAgenda(
      clave: 'ambar',
      nombre: 'Ámbar',
      fondo: Color(0xFFF4B860),
      tinta: Color(0xFF271A05),
      subtinta: Color(0xFF4A330C),
      pastilla: Color(0x1F271A05),
    ),
    TonoTarjetaAgenda(
      clave: 'oceano',
      nombre: 'Océano',
      fondo: Color(0xFF1F5F8B),
      tinta: Color(0xFFFFFFFF),
      subtinta: Color(0xFFE0F2FE),
      pastilla: Color(0x2EFFFFFF),
    ),
    TonoTarjetaAgenda(
      clave: 'grafito',
      nombre: 'Grafito',
      fondo: Color(0xFF27272A),
      tinta: Color(0xFFFAFAFA),
      subtinta: Color(0xFFD4D4D8),
      pastilla: Color(0x26FFFFFF),
    ),
  ];

  static TonoTarjetaAgenda deClave(String clave) =>
      todos.where((t) => t.clave == clave).firstOrNull ?? todos.first;
}

class SubtareaAgenda {
  SubtareaAgenda({required this.id, required this.texto, this.hecho = false});

  factory SubtareaAgenda.fromJson(Map<String, dynamic> j) => SubtareaAgenda(
        id: aTexto(j['id']).isEmpty ? 'st_${DateTime.now().microsecondsSinceEpoch}' : aTexto(j['id']),
        texto: aTexto(j['texto']),
        hecho: aBool(j['hecho']),
      );

  final String id;
  final String texto;
  bool hecho;

  Map<String, dynamic> toJson() => {'id': id, 'texto': texto, 'hecho': hecho};
}

class ParticipanteAgenda {
  const ParticipanteAgenda({
    required this.id,
    required this.nombre,
    required this.iniciales,
    this.estado = 'aceptado',
  });

  factory ParticipanteAgenda.fromJson(Map<String, dynamic> j) {
    final nom = aTexto(j['nombre']);
    final ini = aTexto(j['iniciales']);
    return ParticipanteAgenda(
      id: aInt(j['id']),
      nombre: nom,
      iniciales: ini.isNotEmpty ? ini : _inicialesDe(nom),
      estado: aTexto(j['estado']).isEmpty ? 'aceptado' : aTexto(j['estado']),
    );
  }

  final int id;
  final String nombre;
  final String iniciales;
  final String estado;

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'iniciales': iniciales,
        'estado': estado,
      };
}

String _inicialesDe(String nombre) {
  final partes = nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (partes.isEmpty) return 'U';
  if (partes.length == 1) return partes.first.substring(0, 1).toUpperCase();
  return '${partes[0][0]}${partes[1][0]}'.toUpperCase();
}

class EntradaAgenda {
  EntradaAgenda({
    required this.id,
    this.clienteUuid,
    required this.tipo,
    required this.titulo,
    this.descripcion = '',
    this.ubicacion = '',
    this.fecha,
    this.horaInicio,
    this.horaFin,
    this.todoElDia = false,
    this.color = 'terracota',
    this.prioridad = 'normal',
    this.fijada = false,
    this.completada = false,
    this.repeticion = 'ninguna',
    this.alertas = const [],
    this.subtareas = const [],
    this.etiquetas = const [],
    this.esMia = true,
    this.compartida = false,
    this.creadorNombre = '',
    this.participantes = const [],
    this.pendienteSync = false,
  });

  factory EntradaAgenda.fromJson(Map<String, dynamic> j) {
    final rawAlertas = j['alertas'] is List ? j['alertas'] as List : const [];
    final rawEtiquetas = j['etiquetas'] is List ? j['etiquetas'] as List : const [];
    final creador = aMapa(j['creador']);
    return EntradaAgenda(
      id: aInt(j['id']),
      clienteUuid: aTexto(j['cliente_uuid']).isEmpty ? null : aTexto(j['cliente_uuid']),
      tipo: aTexto(j['tipo']).isEmpty ? 'evento' : aTexto(j['tipo']),
      titulo: aTexto(j['titulo']),
      descripcion: aTexto(j['descripcion']),
      ubicacion: aTexto(j['ubicacion']),
      fecha: aTexto(j['fecha']).isEmpty ? null : aTexto(j['fecha']),
      horaInicio: aTexto(j['hora_inicio']).isEmpty ? null : aTexto(j['hora_inicio']),
      horaFin: aTexto(j['hora_fin']).isEmpty ? null : aTexto(j['hora_fin']),
      todoElDia: aBool(j['todo_el_dia']),
      color: aTexto(j['color']).isEmpty ? 'terracota' : aTexto(j['color']),
      prioridad: aTexto(j['prioridad']).isEmpty ? 'normal' : aTexto(j['prioridad']),
      fijada: aBool(j['fijada']),
      completada: aBool(j['completada']),
      repeticion: aTexto(j['repeticion']).isEmpty ? 'ninguna' : aTexto(j['repeticion']),
      alertas: [for (final x in rawAlertas) aInt(x)],
      subtareas: aListaDeMapas(j['subtareas']).map(SubtareaAgenda.fromJson).toList(),
      etiquetas: [for (final x in rawEtiquetas) if (aTexto(x).isNotEmpty) aTexto(x)],
      esMia: j.containsKey('es_mia') ? aBool(j['es_mia']) : true,
      compartida: aBool(j['compartida']),
      creadorNombre: aTexto(creador['nombre']),
      participantes: aListaDeMapas(j['participantes']).map(ParticipanteAgenda.fromJson).toList(),
      pendienteSync: aBool(j['_pendiente_sync']),
    );
  }

  final int id;
  final String? clienteUuid;
  final String tipo;
  final String titulo;
  final String descripcion;
  final String ubicacion;
  final String? fecha;
  final String? horaInicio;
  final String? horaFin;
  final bool todoElDia;
  final String color;
  final String prioridad;
  final bool fijada;
  final bool completada;
  final String repeticion;
  final List<int> alertas;
  final List<SubtareaAgenda> subtareas;
  final List<String> etiquetas;
  final bool esMia;
  final bool compartida;
  final String creadorNombre;
  final List<ParticipanteAgenda> participantes;
  final bool pendienteSync;

  Map<String, dynamic> toJson() => {
        'id': id,
        if (clienteUuid != null) 'cliente_uuid': clienteUuid,
        'tipo': tipo,
        'titulo': titulo,
        'descripcion': descripcion,
        'ubicacion': ubicacion,
        'fecha': fecha,
        'hora_inicio': horaInicio,
        'hora_fin': horaFin,
        'todo_el_dia': todoElDia,
        'color': color,
        'prioridad': prioridad,
        'fijada': fijada,
        'completada': completada,
        'repeticion': repeticion,
        'alertas': alertas,
        'subtareas': [for (final s in subtareas) s.toJson()],
        'etiquetas': etiquetas,
        'es_mia': esMia,
        'compartida': compartida,
        'creador': {'nombre': creadorNombre},
        'participantes': [for (final p in participantes) p.toJson()],
        if (pendienteSync) '_pendiente_sync': true,
      };

  EntradaAgenda copyWith({
    int? id,
    bool? fijada,
    bool? completada,
    List<SubtareaAgenda>? subtareas,
    bool? pendienteSync,
  }) =>
      EntradaAgenda(
        id: id ?? this.id,
        clienteUuid: clienteUuid,
        tipo: tipo,
        titulo: titulo,
        descripcion: descripcion,
        ubicacion: ubicacion,
        fecha: fecha,
        horaInicio: horaInicio,
        horaFin: horaFin,
        todoElDia: todoElDia,
        color: color,
        prioridad: prioridad,
        fijada: fijada ?? this.fijada,
        completada: completada ?? this.completada,
        repeticion: repeticion,
        alertas: alertas,
        subtareas: subtareas ?? this.subtareas,
        etiquetas: etiquetas,
        esMia: esMia,
        compartida: compartida,
        creadorNombre: creadorNombre,
        participantes: participantes,
        pendienteSync: pendienteSync ?? this.pendienteSync,
      );

  /// Indica si esta actividad está vinculada a «Planificación diaria» (`plan_diaria_{id}` o etiqueta `"Planificación"`).
  bool get esDePlanificacionDiaria {
    if ((clienteUuid ?? '').startsWith('plan_diaria_')) return true;
    for (final et in etiquetas) {
      if (et.toLowerCase().contains('planificaci')) return true;
    }
    return false;
  }

  /// Indica si la entrada se proyecta sobre la fecha `YYYY-MM-DD` (incluyendo recurrencias).
  bool aplicaEnFecha(String ymd) {
    final base = fecha ?? '';
    if (base.isEmpty) return false;
    if (base == ymd) return true;
    if (ymd.compareTo(base) < 0 || repeticion == 'ninguna') return false;
    final dt = DateTime.tryParse(ymd);
    final b = DateTime.tryParse(base);
    if (dt == null || b == null) return false;
    return switch (repeticion) {
      'diaria' => true,
      'habiles' => dt.weekday >= DateTime.monday && dt.weekday <= DateTime.friday,
      'semanal' => dt.weekday == b.weekday,
      'mensual' => dt.day == b.day,
      _ => false,
    };
  }
}

/// Programador nativo de alarmas y recordatorios en Android (funciona 100 % sin conexión).
class AlarmasAgenda {
  AlarmasAgenda._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static const canalId = 'agenda_alarmas_v2';
  static const canalNombre = 'Alarmas de Mi Agenda';
  static const canalDescripcion = 'Alarmas sonoras y recordatorios programados en tu agenda personal';
  static const _baseId = 1 << 25; // Rango reservado para Agenda (33554432..33554500), lejos de chats y rutas.
  static const _maxProgramadas = 48;
  static const _idPrueba = _baseId + _maxProgramadas + 1;
  static bool _tzListo = false;
  static Timer? _timerPrueba;

  @visibleForTesting
  static bool desactivarEnPruebas = false;

  @visibleForTesting
  static int ultimaCantidadProgramada = 0;

  @visibleForTesting
  static int permisosSolicitados = 0;

  @visibleForTesting
  static int pruebasDisparadas = 0;

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Clave canónica `<entradaId>_<YYYY-MM-DD>_<HH:MM>_<offsetMin>` idéntica a la del backend/FCM.
  static String armarClaveAlarma({
    required int entradaId,
    required String fecha,
    required String horaInicio,
    required int offsetMin,
  }) {
    final p = horaInicio.trim().split(':');
    final hh = (p.isNotEmpty ? (int.tryParse(p[0]) ?? 0) : 0).toString().padLeft(2, '0');
    final mm = (p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0).toString().padLeft(2, '0');
    return '${entradaId}_${fecha.trim()}_$hh:${mm}_$offsetMin';
  }

  /// Configuración nativa de notificación sonora continua tipo despertador (`FLAG_INSISTENT` + `timbre_ruta`).
  static AndroidNotificationDetails detallesAlarmaAndroid({
    int timeoutMs = 90000,
    String? textoLargo,
    List<AndroidNotificationAction>? acciones,
  }) =>
      AndroidNotificationDetails(
        canalId,
        canalNombre,
        channelDescription: canalDescripcion,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        sound: const RawResourceAndroidNotificationSound('timbre_ruta'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        additionalFlags: Int32List.fromList(const [4]), // FLAG_INSISTENT: repite el timbre hasta atenderla
        fullScreenIntent: true,
        timeoutAfter: timeoutMs,
        enableVibration: true,
        vibrationPattern: Int64List.fromList(const [0, 500, 200, 500, 200, 700]),
        playSound: true,
        visibility: NotificationVisibility.public,
        icon: 'ic_notificacion',
        color: const Color(0xFFC85A32),
        styleInformation: textoLargo != null && textoLargo.isNotEmpty ? BigTextStyleInformation(textoLargo) : null,
        actions: acciones ??
            const [
              AndroidNotificationAction(
                'apagar_agenda',
                '🔕 Apagar / Ver',
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ],
      );

  static void _asegurarTz() {
    if (_tzListo) return;
    tz_data.initializeTimeZones();
    try {
      // Venezuela UTC-4 como referencia predeterminada de GHM si el huso local no coincide con IANA.
      tz.setLocalLocation(tz.getLocation('America/Caracas'));
    } catch (_) {}
    _tzListo = true;
  }

  /// Solicita permisos de notificaciones y de alarmas exactas en Android al guardar una actividad con alertas.
  static Future<void> solicitarPermisos() async {
    permisosSolicitados++;
    if (desactivarEnPruebas || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final android = _android;
      if (android == null) return;
      await android.requestNotificationsPermission();
      final puedeExactas = await android.canScheduleExactNotifications();
      if (puedeExactas == false) {
        await android.requestExactAlarmsPermission();
      }
    } catch (_) {}
  }

  /// Dispara una prueba corta (~4 s) del timbre real de alarma en el canal `agenda_alarmas_v2`.
  static Future<void> probarTimbre({Duration duracion = const Duration(seconds: 4)}) async {
    pruebasDisparadas++;
    if (desactivarEnPruebas || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await solicitarPermisos();
    await detenerPrueba();
    try {
      await _plugin.show(
        id: _idPrueba,
        title: '🔊 Prueba de alarma · Mi agenda',
        body: 'Así sonarán tus alertas puntuales aunque tengas la pantalla apagada.',
        payload: jsonEncode({'agenda_id': 0, 'prueba': 1}),
        notificationDetails: NotificationDetails(
          android: detallesAlarmaAndroid(
            timeoutMs: duracion.inMilliseconds,
            acciones: const [
              AndroidNotificationAction(
                'detener_prueba_agenda',
                '🔕 Detener',
                showsUserInterface: false,
                cancelNotification: true,
              ),
            ],
          ),
        ),
      );
      _timerPrueba = Timer(duracion, () {
        unawaited(detenerPrueba());
      });
    } catch (_) {}
  }

  /// Detiene de inmediato la alarma de prueba si está sonando.
  static Future<void> detenerPrueba() async {
    _timerPrueba?.cancel();
    _timerPrueba = null;
    if (desactivarEnPruebas || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _plugin.cancel(id: _idPrueba);
    } catch (_) {}
  }

  static Future<void> cancelarTodas() async {
    ultimaCantidadProgramada = 0;
    if (desactivarEnPruebas || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    for (var i = 0; i < _maxProgramadas; i++) {
      try {
        await _plugin.cancel(id: _baseId + i);
      } catch (_) {}
    }
  }

  /// Reprograma las próximas [_maxProgramadas] alertas pendientes del usuario en el reloj del sistema Android.
  static Future<void> reprogramar(List<EntradaAgenda> entradas) async {
    final ahora = DateTime.now();
    final candidatos = <({DateTime disparo, String fechaOcurrencia, EntradaAgenda entrada, int offsetMin})>[];

    for (final e in entradas) {
      if (e.completada || e.alertas.isEmpty || (e.horaInicio ?? '').isEmpty || (e.fecha ?? '').isEmpty) {
        continue;
      }
      final partesHora = e.horaInicio!.split(':');
      if (partesHora.length < 2) continue;
      final hh = int.tryParse(partesHora[0]) ?? 0;
      final mm = int.tryParse(partesHora[1]) ?? 0;

      // Calcula la próxima ocurrencia desde hoy hasta +30 días.
      DateTime? baseEvento;
      if (e.repeticion == 'ninguna') {
        final d = DateTime.tryParse(e.fecha!);
        if (d != null) baseEvento = DateTime(d.year, d.month, d.day, hh, mm);
      } else {
        for (var dOff = 0; dOff <= 31; dOff++) {
          final dia = DateTime(ahora.year, ahora.month, ahora.day).add(Duration(days: dOff));
          final ymd = '${dia.year}-${'${dia.month}'.padLeft(2, '0')}-${'${dia.day}'.padLeft(2, '0')}';
          if (!e.aplicaEnFecha(ymd)) continue;
          final cand = DateTime(dia.year, dia.month, dia.day, hh, mm);
          if (cand.isAfter(ahora.subtract(const Duration(minutes: 1)))) {
            baseEvento = cand;
            break;
          }
        }
      }
      if (baseEvento == null) continue;
      final fechaOcc =
          '${baseEvento.year}-${'${baseEvento.month}'.padLeft(2, '0')}-${'${baseEvento.day}'.padLeft(2, '0')}';

      for (final minAntes in e.alertas) {
        final disparo = baseEvento.subtract(Duration(minutes: minAntes));
        if (disparo.isAfter(ahora.add(const Duration(seconds: 5)))) {
          candidatos.add((disparo: disparo, fechaOcurrencia: fechaOcc, entrada: e, offsetMin: minAntes));
        }
      }
    }

    candidatos.sort((a, b) => a.disparo.compareTo(b.disparo));
    final elegidos = candidatos.take(_maxProgramadas).toList();
    ultimaCantidadProgramada = elegidos.length;

    if (desactivarEnPruebas || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    _asegurarTz();
    await cancelarTodas();
    ultimaCantidadProgramada = elegidos.length;

    for (var i = 0; i < elegidos.length; i++) {
      final item = elegidos[i];
      final d = item.disparo;
      final tzFecha = tz.TZDateTime(tz.local, d.year, d.month, d.day, d.hour, d.minute);
      final cuandoTxt = item.offsetMin == 0
          ? 'Es la hora · ${item.entrada.horaInicio}'
          : 'En ${item.offsetMin} min · ${item.entrada.horaInicio}';
      final cuerpo = [
        cuandoTxt,
        if (item.entrada.ubicacion.isNotEmpty) item.entrada.ubicacion,
        if (item.entrada.descripcion.isNotEmpty) item.entrada.descripcion,
      ].join(' · ');
      final claveAlarma = armarClaveAlarma(
        entradaId: item.entrada.id,
        fecha: item.fechaOcurrencia,
        horaInicio: item.entrada.horaInicio!,
        offsetMin: item.offsetMin,
      );
      final payloadJson = jsonEncode({
        'agenda_id': item.entrada.id,
        'clave_alarma': claveAlarma,
      });
      final detalles = NotificationDetails(
        android: detallesAlarmaAndroid(textoLargo: cuerpo),
      );

      try {
        await _plugin.zonedSchedule(
          id: _baseId + i,
          title: '⏰ ${item.entrada.titulo}',
          body: cuerpo,
          scheduledDate: tzFecha,
          notificationDetails: detalles,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payloadJson,
        );
      } catch (_) {
        try {
          await _plugin.zonedSchedule(
            id: _baseId + i,
            title: '⏰ ${item.entrada.titulo}',
            body: cuerpo,
            scheduledDate: tzFecha,
            notificationDetails: detalles,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: payloadJson,
          );
        } catch (_) {}
      }
    }
  }
}

/// Almacén local y cola de mutaciones offline para «Mi agenda».
class AgendaOffline {
  AgendaOffline._();

  static final AgendaOffline instancia = AgendaOffline._();

  /// Gancho opcional que conecta `ChatsEstado` para refrescar la ficha del grupo «Planificación Diaria»
  /// apenas se edita o marca una actividad vinculada (`plan_diaria_{id}` o etiqueta `"Planificación"`) en `Mi agenda`.
  static VoidCallback? alSincronizarPlanificacion;

  @visibleForTesting
  static Directory? carpetaDePrueba;

  Directory? _dirResuelto;
  final Map<int, Map<String, dynamic>> _mem = {};
  final Set<int> _escritosEnPrueba = {};
  final Set<int> _sincronizando = {};
  int _secuenciaTmp = 0;
  int _versionPrefs = 0;
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  void _notificar() => cambios.value++;

  /// Cantidad de mutaciones de agenda en cola ya cargadas en memoria para [uid] (0 ms).
  int cantidadColaEnMemoria(int uid) => uid <= 0 ? 0 : aListaDeMapas(_mem[uid]?['cola']).length;

  /// Descarta una operación puntual de la cola de agenda desde la Bandeja Central Offline.
  Future<void> descartarOperacionCola(int uid, int indice, {AlmacenLocal? local}) async {
    if (uid <= 0 || indice < 0) return;
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final cola = aListaDeMapas(p['cola']);
    if (indice >= cola.length) return;
    cola.removeAt(indice);
    p['cola'] = cola;
    await _guardarPaquete(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', cola.isEmpty ? '' : '1');
  }

  bool get _discoListo => carpetaDePrueba != null || _dirResuelto != null;

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!prueba.existsSync()) prueba.createSync(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/agenda_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<void> preparar() async {
    await _baseDir();
  }

  Future<Directory?> carpetaUsuario() => _baseDir();

  Future<void> guardarPaqueteExterno(int uid, Map<String, dynamic> paquete) => _guardarPaquete(uid, paquete);

  static String hoyIso() {
    final n = DateTime.now();
    return '${n.year}-${'${n.month}'.padLeft(2, '0')}-${'${n.day}'.padLeft(2, '0')}';
  }

  Future<Map<String, dynamic>> leerPaquete(int uid) async {
    if (uid <= 0) return _paqueteVacio();
    final enMem = _mem[uid];
    if (enMem != null) return enMem;
    if (!_discoListo || (carpetaDePrueba != null && !_escritosEnPrueba.contains(uid))) {
      return _paqueteVacio();
    }
    final dir = await _baseDir();
    if (dir == null) return _paqueteVacio();
    final f = File('${dir.path}/u_$uid.json');
    if (carpetaDePrueba != null) {
      if (!f.existsSync()) return _paqueteVacio();
      try {
        final dec = jsonDecode(f.readAsStringSync());
        if (dec is Map<String, dynamic>) {
          _mem[uid] = dec;
          return dec;
        }
      } catch (_) {}
      return _paqueteVacio();
    }
    if (!await f.exists()) return _paqueteVacio();
    try {
      final dec = jsonDecode(await f.readAsString());
      if (dec is Map<String, dynamic>) {
        _mem[uid] = dec;
        return dec;
      }
    } catch (_) {}
    return _paqueteVacio();
  }

  Map<String, dynamic> _paqueteVacio() => <String, dynamic>{
        'hoy': hoyIso(),
        'preferencias': {'tema': 'arena', 'vista_inicial': 'inicio', 'alerta_defecto_min': 15},
        'entradas': <Map<String, dynamic>>[],
        'cuadernos': <Map<String, dynamic>>[],
        'stickers': <Map<String, dynamic>>[],
        'companeros': <Map<String, dynamic>>[],
        'cola': <Map<String, dynamic>>[],
      };

  Future<void> _guardarPaquete(int uid, Map<String, dynamic> paquete) async {
    if (uid <= 0) return;
    _mem[uid] = paquete;
    _escritosEnPrueba.add(uid);
    _notificar();
    final dir = await _baseDir();
    if (dir == null) return;
    final actual = _mem[uid] ?? paquete;
    try {
      final f = File('${dir.path}/u_$uid.json');
      if (carpetaDePrueba != null) {
        f.writeAsStringSync(jsonEncode(actual), flush: true);
        return;
      }
      final tmp = File('${f.path}.${++_secuenciaTmp}.tmp');
      await tmp.writeAsString(jsonEncode(actual), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Devuelve cuántas actividades pendientes quedan hoy según la copia en memoria (0 ms, ideal para el icono de Mi panel).
  int? pendientesHoyEnMemoria(int uid) {
    final p = _mem[uid];
    if (p == null) return null;
    final hoy = hoyIso();
    final lista = aListaDeMapas(p['entradas']).map(EntradaAgenda.fromJson);
    var n = 0;
    for (final e in lista) {
      if (e.tipo == 'nota' && (e.horaInicio ?? '').isEmpty) continue;
      if (e.aplicaEnFecha(hoy) && !e.completada) n++;
    }
    return n;
  }

  /// Sincroniza primero la cola local pendiente y luego descarga el paquete fresco del servidor, reprogramando alarmas.
  Future<Map<String, dynamic>> sincronizarDesdeServidor(
    Api api,
    int uid, {
    int? anio,
    AlmacenLocal? local,
  }) async {
    if (uid <= 0) return _paqueteVacio();
    await sincronizarColaPendiente(api, uid, local: local);

    final query = anio != null ? {'anio': '$anio'} : null;
    final r = exigirExito(await api.get('/mi-panel/agenda/datos', query: query));
    final previo = await leerPaquete(uid);
    final colaRestante = aListaDeMapas(previo['cola']);

    // Conserva entradas aún pendientes en la cola local si alguna no pudo subir todavía.
    final servidor = aListaDeMapas(r['entradas']);
    final uuidsServidor = <String>{
      for (final s in servidor)
        if (aTexto(s['cliente_uuid']).isNotEmpty) aTexto(s['cliente_uuid']),
    };
    for (final localRow in aListaDeMapas(previo['entradas'])) {
      if (aBool(localRow['_pendiente_sync'])) {
        final cu = aTexto(localRow['cliente_uuid']);
        if (cu.isNotEmpty && !uuidsServidor.contains(cu)) {
          servidor.insert(0, localRow);
        }
      }
    }

    final cuadernosServidor = aListaDeMapas(r['cuadernos']);
    final uuidsCuadServidor = <String>{
      for (final c in cuadernosServidor)
        if (aTexto(c['cliente_uuid']).isNotEmpty) aTexto(c['cliente_uuid']),
    };
    for (final localCuad in aListaDeMapas(previo['cuadernos'])) {
      if (aBool(localCuad['_pendiente_sync'])) {
        final cu = aTexto(localCuad['cliente_uuid']);
        if (cu.isNotEmpty && !uuidsCuadServidor.contains(cu)) {
          cuadernosServidor.insert(0, localCuad);
        }
      }
    }

    final stickersPrevios = aListaDeMapas(previo['stickers']);
    final stickersServidor = aListaDeMapas(r['stickers']);
    for (final stRem in stickersServidor) {
      final locMatch = stickersPrevios
          .where((x) =>
              aInt(x['id']) == aInt(stRem['id']) ||
              (aTexto(stRem['cliente_uuid']).isNotEmpty && aTexto(x['cliente_uuid']) == aTexto(stRem['cliente_uuid'])))
          .firstOrNull;
      if (locMatch != null && aTexto(locMatch['ruta_local']).isNotEmpty) {
        stRem['ruta_local'] = locMatch['ruta_local'];
      }
    }
    final uuidsStkServidor = <String>{
      for (final s in stickersServidor)
        if (aTexto(s['cliente_uuid']).isNotEmpty) aTexto(s['cliente_uuid']),
    };
    for (final localStk in stickersPrevios) {
      if (aBool(localStk['_pendiente_sync'])) {
        final cu = aTexto(localStk['cliente_uuid']);
        if (cu.isNotEmpty && !uuidsStkServidor.contains(cu)) {
          stickersServidor.insert(0, localStk);
        }
      }
    }

    final fusionado = <String, dynamic>{
      'guardado_en': DateTime.now().toIso8601String(),
      'hoy': aTexto(r['hoy']).isEmpty ? hoyIso() : aTexto(r['hoy']),
      'preferencias': aMapa(r['preferencias']).isEmpty
          ? aMapa(previo['preferencias'])
          : aMapa(r['preferencias']),
      'entradas': servidor,
      'cuadernos': cuadernosServidor.isEmpty && !r.containsKey('cuadernos')
          ? aListaDeMapas(previo['cuadernos'])
          : cuadernosServidor,
      'stickers': stickersServidor.isEmpty && !r.containsKey('stickers')
          ? stickersPrevios
          : stickersServidor,
      'companeros': aListaDeMapas(r['companeros']),
      'conteo_dias_anio': aMapa(r['conteo_dias_anio']),
      'cola': colaRestante,
    };
    await _guardarPaquete(uid, fusionado);
    await AlarmasAgenda.reprogramar(servidor.map(EntradaAgenda.fromJson).toList());
    return fusionado;
  }

  /// Guarda una entrada (online directo o encolada 100 % offline si no hay señal) y reprograma alarmas al instante.
  Future<EntradaAgenda> guardarEntrada(
    Api api,
    int uid,
    Map<String, dynamic> campos, {
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final entradas = aListaDeMapas(p['entradas']);
    final cola = aListaDeMapas(p['cola']);

    final idExistente = aInt(campos['id']);
    final existenteMap = idExistente > 0
        ? entradas.where((x) => aInt(x['id']) == idExistente).firstOrNull
        : null;
    final existenteObj = existenteMap != null ? EntradaAgenda.fromJson(existenteMap) : null;
    final uuidPrevio = existenteObj?.clienteUuid ?? '';
    final uuid = aTexto(campos['cliente_uuid']).isNotEmpty
        ? aTexto(campos['cliente_uuid'])
        : (uuidPrevio.isNotEmpty
            ? uuidPrevio
            : 'ag_${uid}_${DateTime.now().microsecondsSinceEpoch}');

    final etiquetasEnviadas = <String>[
      if (campos['etiquetas'] is List)
        for (final x in campos['etiquetas'] as List)
          if (aTexto(x).trim().isNotEmpty) aTexto(x).trim(),
    ];
    final etiquetasPrevias = existenteObj?.etiquetas ?? const <String>[];
    final etiquetasFinales = <String>[
      ...(etiquetasEnviadas.isNotEmpty ? etiquetasEnviadas : etiquetasPrevias),
    ];
    // Si la entrada viene vinculada a Planificación diaria, nunca perder su etiqueta visual.
    if ((uuid.startsWith('plan_diaria_') || (existenteObj?.esDePlanificacionDiaria ?? false)) &&
        !etiquetasFinales.any((e) => e.toLowerCase().contains('planificaci'))) {
      final originalPlan = etiquetasPrevias.where((e) => e.toLowerCase().contains('planificaci')).firstOrNull;
      etiquetasFinales.add(originalPlan ?? 'Planificación');
    }

    final payload = <String, dynamic>{
      ...campos,
      'cliente_uuid': uuid,
      if (etiquetasFinales.isNotEmpty || campos.containsKey('etiquetas')) 'etiquetas': etiquetasFinales,
    };

    try {
      final r = exigirExito(await api.postJson('/mi-panel/agenda/guardar', payload));
      final guardada = EntradaAgenda.fromJson(aMapa(r['entrada']));
      final idx = entradas.indexWhere(
        (x) => aInt(x['id']) == guardada.id || (uuid.isNotEmpty && aTexto(x['cliente_uuid']) == uuid),
      );
      if (idx >= 0) {
        entradas[idx] = guardada.toJson();
      } else {
        entradas.insert(0, guardada.toJson());
      }
      p['entradas'] = entradas;
      await _guardarPaquete(uid, p);
      await AlarmasAgenda.reprogramar(entradas.map(EntradaAgenda.fromJson).toList());
      if (guardada.esDePlanificacionDiaria || (existenteObj?.esDePlanificacionDiaria ?? false)) {
        alSincronizarPlanificacion?.call();
      }
      return guardada;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }

    // Respaldo 100 % sin conexión: guarda en el paquete local, encola la operación y programa la alarma nativa.
    final idLocal = idExistente != 0 ? idExistente : -DateTime.now().millisecondsSinceEpoch;
    final companeros = aListaDeMapas(p['companeros']);
    final partIds = campos['participantes'] is List ? campos['participantes'] as List : const [];
    final partObjs = <Map<String, dynamic>>[
      for (final rawId in partIds)
        () {
          final pid = aInt(rawId);
          final encontrado = companeros.where((c) => aInt(c['id']) == pid).firstOrNull;
          return encontrado ?? {'id': pid, 'nombre': 'Compañero', 'iniciales': 'C', 'estado': 'aceptado'};
        }(),
    ];

    final localEntrada = EntradaAgenda.fromJson({
      ...payload,
      'id': idLocal,
      'es_mia': true,
      'compartida': partObjs.isNotEmpty,
      'participantes': partObjs,
      '_pendiente_sync': true,
    });

    final idx = entradas.indexWhere((x) => aInt(x['id']) == idLocal || aTexto(x['cliente_uuid']) == uuid);
    if (idx >= 0) {
      entradas[idx] = localEntrada.toJson();
    } else {
      entradas.insert(0, localEntrada.toJson());
    }
    cola.removeWhere((op) => aTexto(op['accion']) == 'guardar' && aTexto(op['cliente_uuid']) == uuid);
    cola.add({
      'accion': 'guardar',
      'cliente_uuid': uuid,
      'id_local': idLocal,
      'payload': payload,
    });
    p['entradas'] = entradas;
    p['cola'] = cola;
    await _guardarPaquete(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    await AlarmasAgenda.reprogramar(entradas.map(EntradaAgenda.fromJson).toList());
    return localEntrada;
  }

  Future<EntradaAgenda?> alternarCompletada(
    Api api,
    int uid,
    int entradaId, {
    String? subtareaId,
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final entradas = aListaDeMapas(p['entradas']);
    final idx = entradas.indexWhere((x) => aInt(x['id']) == entradaId);
    if (idx < 0) return null;

    final actual = EntradaAgenda.fromJson(entradas[idx]);
    EntradaAgenda optimista;
    bool? nuevoEstado;
    if (subtareaId != null && subtareaId.isNotEmpty) {
      final nuevas = [
        for (final s in actual.subtareas)
          SubtareaAgenda(id: s.id, texto: s.texto, hecho: s.id == subtareaId ? !s.hecho : s.hecho),
      ];
      optimista = actual.copyWith(subtareas: nuevas);
    } else {
      nuevoEstado = !actual.completada;
      optimista = actual.copyWith(completada: nuevoEstado);
    }
    entradas[idx] = optimista.toJson();
    p['entradas'] = entradas;
    await _guardarPaquete(uid, p);
    await AlarmasAgenda.reprogramar(entradas.map(EntradaAgenda.fromJson).toList());

    if (entradaId > 0) {
      try {
        final r = exigirExito(await api.postJson('/mi-panel/agenda/$entradaId/completar', {
          if (nuevoEstado != null) 'completada': nuevoEstado,
          if (subtareaId != null) 'subtarea_id': subtareaId,
        }));
        final fresca = EntradaAgenda.fromJson(aMapa(r['entrada']));
        entradas[idx] = fresca.toJson();
        p['entradas'] = entradas;
        await _guardarPaquete(uid, p);
        if (fresca.esDePlanificacionDiaria || actual.esDePlanificacionDiaria) {
          alSincronizarPlanificacion?.call();
        }
        return fresca;
      } on ApiError catch (e) {
        if (!e.sinRed) rethrow;
      }
    }

    // Sin red o con ID temporal negativo: si tiene operación `guardar` en cola la actualiza, o encola `completar`.
    final cola = aListaDeMapas(p['cola']);
    if (entradaId < 0) {
      for (final op in cola) {
        if (aTexto(op['accion']) == 'guardar' && aInt(op['id_local']) == entradaId) {
          final pl = Map<String, dynamic>.from(aMapa(op['payload']));
          pl['completada'] = optimista.completada;
          pl['subtareas'] = [for (final s in optimista.subtareas) s.toJson()];
          op['payload'] = pl;
        }
      }
    } else {
      cola.add({
        'accion': 'completar',
        'id': entradaId,
        if (nuevoEstado != null) 'completada': nuevoEstado,
        if (subtareaId != null) 'subtarea_id': subtareaId,
      });
    }
    p['cola'] = cola;
    await _guardarPaquete(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    return optimista;
  }

  Future<EntradaAgenda?> alternarFijada(
    Api api,
    int uid,
    int entradaId, {
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final entradas = aListaDeMapas(p['entradas']);
    final idx = entradas.indexWhere((x) => aInt(x['id']) == entradaId);
    if (idx < 0) return null;

    final actual = EntradaAgenda.fromJson(entradas[idx]);
    final nuevoFijada = !actual.fijada;
    final optimista = actual.copyWith(fijada: nuevoFijada);
    entradas[idx] = optimista.toJson();
    p['entradas'] = entradas;
    await _guardarPaquete(uid, p);

    if (entradaId > 0) {
      try {
        final r = exigirExito(await api.postJson('/mi-panel/agenda/$entradaId/fijar', {'fijada': nuevoFijada}));
        final fresca = EntradaAgenda.fromJson(aMapa(r['entrada']));
        entradas[idx] = fresca.toJson();
        p['entradas'] = entradas;
        await _guardarPaquete(uid, p);
        if (fresca.esDePlanificacionDiaria || actual.esDePlanificacionDiaria) {
          alSincronizarPlanificacion?.call();
        }
        return fresca;
      } on ApiError catch (e) {
        if (!e.sinRed) rethrow;
      }
    }

    final cola = aListaDeMapas(p['cola']);
    if (entradaId < 0) {
      for (final op in cola) {
        if (aTexto(op['accion']) == 'guardar' && aInt(op['id_local']) == entradaId) {
          final pl = Map<String, dynamic>.from(aMapa(op['payload']));
          pl['fijada'] = nuevoFijada;
          op['payload'] = pl;
        }
      }
    } else {
      cola.add({'accion': 'fijar', 'id': entradaId, 'fijada': nuevoFijada});
    }
    p['cola'] = cola;
    await _guardarPaquete(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    return optimista;
  }

  Future<void> eliminarEntrada(
    Api api,
    int uid,
    int entradaId, {
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final entradas = aListaDeMapas(p['entradas']);
    entradas.removeWhere((x) => aInt(x['id']) == entradaId);
    final cola = aListaDeMapas(p['cola']);

    if (entradaId < 0) {
      cola.removeWhere((op) => aInt(op['id_local']) == entradaId);
      p['entradas'] = entradas;
      p['cola'] = cola;
      await _guardarPaquete(uid, p);
      await AlarmasAgenda.reprogramar(entradas.map(EntradaAgenda.fromJson).toList());
      return;
    }

    p['entradas'] = entradas;
    await _guardarPaquete(uid, p);
    await AlarmasAgenda.reprogramar(entradas.map(EntradaAgenda.fromJson).toList());

    try {
      await api.postJson('/mi-panel/agenda/$entradaId/eliminar', const {});
      return;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }

    cola.add({'accion': 'eliminar', 'id': entradaId});
    p['cola'] = cola;
    await _guardarPaquete(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
  }

  Future<void> guardarPreferencias(
    Api api,
    int uid, {
    String? tema,
    String? vistaInicial,
    int? alertaDefectoMin,
    AlmacenLocal? local,
  }) async {
    final miVersion = ++_versionPrefs;
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final prefs = Map<String, dynamic>.from(aMapa(p['preferencias']));
    if (tema != null) prefs['tema'] = tema;
    if (vistaInicial != null) prefs['vista_inicial'] = vistaInicial;
    if (alertaDefectoMin != null) prefs['alerta_defecto_min'] = alertaDefectoMin;
    p['preferencias'] = prefs;
    await _guardarPaquete(uid, p);
    if (miVersion != _versionPrefs) return;

    final actuales = Map<String, dynamic>.from(aMapa((_mem[uid] ?? p)['preferencias']));
    try {
      await api.postJson('/mi-panel/agenda/preferencias', actuales);
      return;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }

    if (miVersion != _versionPrefs) return;
    final pCola = Map<String, dynamic>.from(await leerPaquete(uid));
    final cola = aListaDeMapas(pCola['cola'])..removeWhere((op) => aTexto(op['accion']) == 'preferencias');
    cola.add({'accion': 'preferencias', 'payload': actuales});
    pCola['cola'] = cola;
    await _guardarPaquete(uid, pCola);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
  }

  /// Sube las operaciones pendientes en orden cronológico cuando regresa el internet.
  Future<int> sincronizarColaPendiente(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0 || _sincronizando.contains(uid)) return 0;
    final p = Map<String, dynamic>.from(await leerPaquete(uid));
    final cola = aListaDeMapas(p['cola']);
    if (cola.isEmpty) {
      await local?.guardar('u_${uid}_hay_cola_agenda', '');
      return 0;
    }

    _sincronizando.add(uid);
    var procesadas = 0;
    var tocoPlanificacion = false;
    final restantes = <Map<String, dynamic>>[];
    final entradas = aListaDeMapas(p['entradas']);
    final cuadernos = aListaDeMapas(p['cuadernos']);
    final stickers = aListaDeMapas(p['stickers']);

    try {
      for (var i = 0; i < cola.length; i++) {
        final op = cola[i];
        final acc = aTexto(op['accion']);
        try {
          if (acc == 'guardar') {
            final pl = Map<String, dynamic>.from(aMapa(op['payload']));
            if (aInt(pl['id']) <= 0) pl.remove('id');
            final r = exigirExito(await api.postJson('/mi-panel/agenda/guardar', pl));
            final real = EntradaAgenda.fromJson(aMapa(r['entrada']));
            final idLoc = aInt(op['id_local']);
            final cu = aTexto(op['cliente_uuid']);
            final idx = entradas.indexWhere((x) => aInt(x['id']) == idLoc || aTexto(x['cliente_uuid']) == cu);
            if (idx >= 0) entradas[idx] = real.toJson();
            if (real.esDePlanificacionDiaria || cu.startsWith('plan_diaria_')) {
              tocoPlanificacion = true;
            }
            procesadas++;
          } else if (acc == 'completar') {
            final id = aInt(op['id']);
            final r = await api.postJson('/mi-panel/agenda/$id/completar', {
              if (op.containsKey('completada')) 'completada': op['completada'],
              if (op['subtarea_id'] != null) 'subtarea_id': op['subtarea_id'],
            });
            final entRem = r['entrada'] is Map ? EntradaAgenda.fromJson(aMapa(r['entrada'])) : null;
            final entLoc = entradas.where((x) => aInt(x['id']) == id).firstOrNull;
            if ((entRem?.esDePlanificacionDiaria ?? false) ||
                (entLoc != null && EntradaAgenda.fromJson(entLoc).esDePlanificacionDiaria)) {
              tocoPlanificacion = true;
            }
            procesadas++;
          } else if (acc == 'fijar') {
            final id = aInt(op['id']);
            await api.postJson('/mi-panel/agenda/$id/fijar', {
              if (op.containsKey('fijada')) 'fijada': op['fijada'],
            });
            procesadas++;
          } else if (acc == 'eliminar') {
            final id = aInt(op['id']);
            await api.postJson('/mi-panel/agenda/$id/eliminar', const {});
            procesadas++;
          } else if (acc == 'preferencias') {
            await api.postJson('/mi-panel/agenda/preferencias', aMapa(op['payload']));
            procesadas++;
          } else if (acc.startsWith('nb_')) {
            final okNb = await NotebookOffline.instancia.procesarOperacionCola(api, op, cuadernos, stickers: stickers);
            if (okNb) procesadas++;
          }
        } on ApiError catch (e) {
          if (e.sinRed) {
            restantes.addAll(cola.sublist(i));
            break;
          }
        } catch (_) {}
      }

      p['entradas'] = entradas;
      p['cuadernos'] = cuadernos;
      p['stickers'] = stickers;
      p['cola'] = restantes;
      await _guardarPaquete(uid, p);
      await local?.guardar('u_${uid}_hay_cola_agenda', restantes.isEmpty ? '' : '1');
      if (tocoPlanificacion) {
        alSincronizarPlanificacion?.call();
      }
    } finally {
      _sincronizando.remove(uid);
    }
    return procesadas;
  }

  Future<void> borrarTodo() async {
    _mem.clear();
    _escritosEnPrueba.clear();
    await AlarmasAgenda.cancelarTodas();
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
    _notificar();
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._mem.clear();
    instancia._escritosEnPrueba.clear();
    instancia._sincronizando.clear();
    instancia._secuenciaTmp = 0;
    instancia._versionPrefs = 0;
    instancia._dirResuelto = null;
    alSincronizarPlanificacion = null;
    carpetaDePrueba = null;
    AlarmasAgenda.ultimaCantidadProgramada = 0;
    AlarmasAgenda.permisosSolicitados = 0;
    AlarmasAgenda.pruebasDisparadas = 0;
  }
}
