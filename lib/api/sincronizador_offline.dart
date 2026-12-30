import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../estado/chats_estado.dart';
import '../modelos/arranque.dart';
import '../modelos/conversacion.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/mi_panel.dart';
import '../modelos/util.dart';
import '../ui/herramientas_chat.dart' show HerramientasDelChat;
import 'almacen_local.dart';
import 'agenda_offline.dart';
import 'api.dart';
import 'borradores.dart';
import 'catalogo_offline.dart';
import 'cobros_offline.dart';
import 'descarga_segundo_plano.dart';
import 'pos_offline.dart';
import 'red_telefono.dart';
import 'visitas_offline.dart';

/// Semáforo cooperativo ultra-liviano para paralelizar peticiones JSON sin saturar RAM ni el servidor.
class _SemaforoLiviano {
  _SemaforoLiviano(this.maximo);

  final int maximo;
  int _activos = 0;
  final List<Completer<void>> _cola = [];

  Future<T> ejecutar<T>(Future<T> Function() tarea) async {
    if (_activos >= maximo) {
      final c = Completer<void>();
      _cola.add(c);
      await c.future;
    }
    _activos++;
    try {
      return await tarea();
    } finally {
      _activos--;
      if (_cola.isNotEmpty) {
        _cola.removeAt(0).complete();
      }
    }
  }
}

/// Descarga programada en segundo plano (automática en Wi-Fi a las 12:00 p. m. y 1:00 a. m. estilo copia de WhatsApp,
/// y manual en cualquier momento del día para cada vendedor) con concurrencia controlada para máxima velocidad:
/// menús `⊞`, chats y fichas recientes, `Mi panel` completo (Pedidos, Proceso de facturación completo con Predespacho
/// y Transferencias, Ventas con períodos/facturas, Metas con comisiones, TECNOGHM, Conteo, Vehículos, Cashea),
/// ruta del día + cartera + plantillas, cobros, inicio/clientes POS y almacenes + fotos deduplicadas del catálogo.
class SincronizadorOffline extends ChangeNotifier {
  SincronizadorOffline._() {
    DescargaSegundoPlano.instancia.alDetener = () => detener();
  }

  static final SincronizadorOffline instancia = SincronizadorOffline._();

  /// Clave compartida del interruptor en Ajustes (encendido por defecto).
  static const claveActivo = 'ajustes_descarga_offline_wifi';

  /// Horas del día (formato 24 h) en que se dispara la copia automática por Wi-Fi, estilo WhatsApp.
  static const List<int> horasAutomaticas = [1, 12];

  static const Duration ttlRapido = Duration(hours: 2);
  static const Duration ttlCatalogo = Duration(hours: 11);

  /// Para pruebas deterministas sin reloj externo.
  @visibleForTesting
  DateTime Function() ahora = DateTime.now;

  bool _preferenciaCargada = false;
  int _usuarioResumen = 0;

  bool activo = true;
  bool descargando = false;
  String etapaActual = '';
  double? progreso;
  String? ultimaSincronizacionIso;
  String? ultimoResumen;
  String? ultimoError;

  bool _forzadaManual = false;
  bool _cancelado = false;
  CanceladorDescargaCatalogo? _canceladorCatalogo;
  VoidCallback? _quitarEscuchaWifi;
  Timer? _timerHorario;
  Future<void> Function()? _accionHorarioVivo;

  static String _fechaIso(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  /// Devuelve el identificador del turno automático activo si [dt] cae en los horarios programados:
  /// - Turno `1:00 a. m.` (ventana de madrugada `01:00`–`04:59` antes de iniciar jornada).
  /// - Turno `12:00 p. m.` (ventana de mediodía `12:00`–`12:59`).
  /// El resto del día devuelve `null` para que la app no interrumpa con descargas automáticas y sea manual.
  static String? turnoAutomaticoEn(DateTime dt) {
    final f = _fechaIso(dt);
    if (dt.hour >= 1 && dt.hour < 5) return '${f}_01';
    if (dt.hour == 12) return '${f}_12';
    return null;
  }

  /// Desfase determinista de `0..12` minutos por usuario para escalonar las descargas de `1:00 a. m.` y `12:00 p. m.`
  /// y evitar que todos los teléfonos golpeen al servidor en el mismo segundo.
  static int desfaseMinutosDeUsuario(int usuarioId) => usuarioId <= 0 ? 0 : ((usuarioId * 7) % 13);

  /// Calcula la fecha/hora exacta del próximo turno automático (`1:00 a. m.` o `12:00 p. m.`) posterior a [desde],
  /// aplicando el desfase determinista de [usuarioId] cuando se conoce (`0..12 min`).
  static DateTime proximoHorarioAutomatico(DateTime desde, {int usuarioId = 0}) {
    final minOffset = desfaseMinutosDeUsuario(usuarioId);
    final segOffset = usuarioId <= 0 ? 2 : (((usuarioId * 13) % 50) + 2);
    DateTime? mejor;
    for (var dias = 0; dias <= 1; dias++) {
      final base = DateTime(desde.year, desde.month, desde.day).add(Duration(days: dias));
      for (final h in horasAutomaticas) {
        final cand = DateTime(base.year, base.month, base.day, h, minOffset, segOffset);
        if (cand.isAfter(desde) && (mejor == null || cand.isBefore(mejor))) {
          mejor = cand;
        }
      }
    }
    return mejor ?? desde.add(const Duration(hours: 6));
  }

  /// Activa el reloj interno y el `AlarmManager` de Android para ejecutar las descargas de `1:00 a. m.` y `12:00 p. m.`.
  void programarHorarios({
    required Api api,
    required AlmacenLocal? local,
    required Arranque? Function() leerArranque,
    ChatsEstado? Function()? leerChats,
  }) {
    final uidActual = leerArranque()?.usuarioId ?? _usuarioResumen;
    if (uidActual > 0) _usuarioResumen = uidActual;
    _accionHorarioVivo = () async {
      final arr = leerArranque();
      if (arr == null) return;
      await intentarAutomatico(
        api: api,
        local: local,
        arranque: arr,
        chats: leerChats?.call(),
      );
    };
    DescargaSegundoPlano.instancia.alDispararHorario = () {
      final fn = _accionHorarioVivo;
      if (fn != null) unawaited(fn());
      _rearmarTimerHorario();
    };
    _rearmarTimerHorario();
    unawaited(DescargaSegundoPlano.instancia.programarHorario(
      activo: activo,
      desfaseMin: desfaseMinutosDeUsuario(uidActual),
    ));
  }

  void _rearmarTimerHorario() {
    _timerHorario?.cancel();
    _timerHorario = null;
    if (!activo || _accionHorarioVivo == null) return;
    final ref = ahora();
    final prox = proximoHorarioAutomatico(ref, usuarioId: _usuarioResumen);
    final espera = prox.difference(ref);
    final duracion = espera.isNegative ? const Duration(seconds: 5) : espera;
    _timerHorario = Timer(duracion, () {
      final fn = _accionHorarioVivo;
      if (fn != null) unawaited(fn());
      _rearmarTimerHorario();
    });
  }

  /// Cancela únicamente el temporizador en memoria al cerrar `InicioPantalla`.
  void cancelarHorarios() {
    _timerHorario?.cancel();
    _timerHorario = null;
    _accionHorarioVivo = null;
    DescargaSegundoPlano.instancia.alDispararHorario = null;
  }

  /// Carga la preferencia global del interruptor y el último estado guardado para [usuarioId].
  Future<void> cargarPreferencia(AlmacenLocal? local, {int usuarioId = 0}) async {
    if (local == null) return;
    if (!_preferenciaCargada) {
      final raw = await local.leer(claveActivo);
      activo = raw != '0';
      _preferenciaCargada = true;
    }
    if (usuarioId > 0 && _usuarioResumen != usuarioId) {
      _usuarioResumen = usuarioId;
      final en = await local.leer('u${usuarioId}_off_sync_en');
      final res = await local.leer('u${usuarioId}_off_sync_resumen');
      ultimaSincronizacionIso = (en != null && en.isNotEmpty) ? en : null;
      ultimoResumen = (res != null && res.isNotEmpty) ? res : null;
      ultimoError = null;
    }
    notifyListeners();
  }

  /// Activa o apaga el interruptor de descarga automática en Wi-Fi (12:00 p. m. y 1:00 a. m.).
  Future<void> ponerActivo(
    bool valor, {
    AlmacenLocal? local,
    Api? api,
    Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    activo = valor;
    _preferenciaCargada = true;
    if (!valor) {
      detener();
    }
    _rearmarTimerHorario();
    final uid = arranque?.usuarioId ?? _usuarioResumen;
    unawaited(DescargaSegundoPlano.instancia.programarHorario(
      activo: valor,
      desfaseMin: desfaseMinutosDeUsuario(uid),
    ));
    notifyListeners();
    await local?.guardar(claveActivo, valor ? '1' : '0');
    if (valor && api != null && local != null && arranque != null) {
      unawaited(intentarAutomatico(api: api, local: local, arranque: arranque, chats: chats));
    }
  }

  /// Cancela cualquier descarga en curso (por ejemplo al salir de Wi-Fi, tocar «Detener», apagar el ajuste o cerrar sesión).
  void detener({bool limpiarResumen = false}) {
    _cancelado = true;
    _canceladorCatalogo?.cancelar();
    _quitarEscuchaWifi?.call();
    _quitarEscuchaWifi = null;
    if (limpiarResumen) {
      cancelarHorarios();
      unawaited(DescargaSegundoPlano.instancia.programarHorario(activo: false));
    }
    unawaited(DescargaSegundoPlano.instancia.terminar());
    if (limpiarResumen) {
      _usuarioResumen = 0;
      ultimaSincronizacionIso = null;
      ultimoResumen = null;
      ultimoError = null;
    }
    if (descargando || limpiarResumen) {
      descargando = false;
      etapaActual = '';
      progreso = null;
      notifyListeners();
    }
  }

  /// Restablece el estado interno entre pruebas automatizadas.
  @visibleForTesting
  void reiniciarParaPruebas() {
    detener(limpiarResumen: true);
    DescargaSegundoPlano.instancia.alDetener = () => detener();
    _preferenciaCargada = false;
    activo = true;
    ahora = DateTime.now;
  }

  /// Dispara la preparación automática SOLO dentro de las ventanas horarias programadas (`1:00 a. m.` y `12:00 p. m.`),
  /// si el interruptor está encendido y el teléfono está conectado por Wi-Fi.
  Future<void> intentarAutomatico({
    required Api api,
    required AlmacenLocal? local,
    required Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    if (local == null || arranque == null || arranque.usuarioId <= 0) return;
    await cargarPreferencia(local, usuarioId: arranque.usuarioId);
    if (!activo || descargando) return;
    final turno = turnoAutomaticoEn(ahora());
    if (turno == null) return;
    if (!await RedTelefono.instancia.enWifi()) return;

    final uid = arranque.usuarioId;
    final ultimoTurno = await local.leer('u${uid}_off_sync_turno_auto');
    if (ultimoTurno == turno) {
      final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
      final hayFotosPend = resumenesPrevios.values.any((r) => r.fotosCortadasPorRed);
      if (!hayFotosPend && resumenesPrevios.isNotEmpty) return;
    }

    await _ejecutar(
      api: api,
      local: local,
      arranque: arranque,
      chats: chats,
      forzar: false,
      turnoProgramado: turno,
    );
  }

  /// Fuerza una sincronización completa manual desde Ajustes o Mi panel a cualquier hora del día.
  Future<void> descargarAhora({
    required Api api,
    required AlmacenLocal? local,
    required Arranque? arranque,
    ChatsEstado? chats,
  }) async {
    if (local == null || arranque == null || arranque.usuarioId <= 0 || descargando) return;
    await cargarPreferencia(local, usuarioId: arranque.usuarioId);
    await _ejecutar(
      api: api,
      local: local,
      arranque: arranque,
      chats: chats,
      forzar: true,
      turnoProgramado: turnoAutomaticoEn(ahora()),
    );
  }

  bool _fresco(String? iso, Duration ttl, {required bool mismoDia}) {
    if (iso == null || iso.trim().isEmpty) return false;
    final t = DateTime.tryParse(iso.trim());
    if (t == null) return false;
    final ref = ahora();
    if (mismoDia) {
      if (t.year != ref.year || t.month != ref.month || t.day != ref.day) return false;
    }
    return ref.difference(t).abs() < ttl;
  }

  Future<void> _ejecutar({
    required Api api,
    required AlmacenLocal local,
    required Arranque arranque,
    ChatsEstado? chats,
    required bool forzar,
    String? turnoProgramado,
  }) async {
    final uid = arranque.usuarioId;
    final tokenInicial = api.token;
    if (tokenInicial == null || tokenInicial.isEmpty || uid <= 0) return;

    final esTurnoNuevo = turnoProgramado != null &&
        turnoProgramado != await local.leer('u${uid}_off_sync_turno_auto');
    final syncRapidoEn = await local.leer('u${uid}_off_sync_rapido_en');
    final syncCatEn = await local.leer('u${uid}_off_sync_catalogo_en');
    final rapidoVencido = forzar || esTurnoNuevo || !_fresco(syncRapidoEn, ttlRapido, mismoDia: true);
    final catalogoVencido = forzar || esTurnoNuevo || !_fresco(syncCatEn, ttlCatalogo, mismoDia: false);

    if (!rapidoVencido && !catalogoVencido) {
      final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
      final hayFotosPend = resumenesPrevios.values.any((r) => r.fotosCortadasPorRed);
      if (!hayFotosPend && resumenesPrevios.isNotEmpty) {
        if (turnoProgramado != null) {
          await local.guardar('u${uid}_off_sync_turno_auto', turnoProgramado);
        }
        return;
      }
    }

    descargando = true;
    _forzadaManual = forzar;
    _cancelado = false;
    _canceladorCatalogo = CanceladorDescargaCatalogo();
    DescargaSegundoPlano.instancia.alDetener = () => detener();
    etapaActual = 'Preparando material sin conexión…';
    progreso = 0.03;
    ultimoError = null;
    notifyListeners();
    unawaited(DescargaSegundoPlano.instancia.iniciar(
      titulo: 'Descargando material sin conexión',
      detalle: etapaActual,
    ));

    void escucharWifi() {
      void alCambiar() {
        if (!_forzadaManual && !RedTelefono.instancia.enWifiActual.value) {
          _cancelado = true;
          _canceladorCatalogo?.cancelar();
        }
      }

      RedTelefono.instancia.enWifiActual.addListener(alCambiar);
      _quitarEscuchaWifi = () => RedTelefono.instancia.enWifiActual.removeListener(alCambiar);
    }

    if (!forzar) escucharWifi();

    bool abortar() => _cancelado || api.token != tokenInicial;

    var tablerosOk = 0;
    var rutaLista = false;
    var cobrosOk = 0;
    var almacenesOk = 0;
    var fotosOk = 0;

    try {
      await Future.wait([
        CatalogoOffline.instancia.preparar(),
        PosOffline.preparar(),
        CobrosOffline.instancia.preparar(),
        AgendaOffline.instancia.preparar(),
      ]);
      if (abortar()) return;

      // 1. Menús ⊞ y fichas recientes de los chats prioritarios en paralelo.
      _fijarEtapa('Preparando chats y fichas…', 0.08);
      if (chats != null) {
        await Future.wait([
          chats.precalentarHerramientas(maxChats: 10),
          _precargarChatsYFichas(api, local, uid, chats, abortar),
        ]);
        if (abortar()) return;
      }

      final clavesHerr = await _herramientasConocidas(local, uid, arranque, chats: chats);

      // 2. Mi panel completo (Pedidos, Proceso + Predespacho, Ventas, Metas, TECNOGHM, Conteos, Vehículos) + Agenda y POS.
      if (rapidoVencido) {
        _fijarEtapa('Sincronizando Mi panel, proceso, ventas y metas…', 0.16);
        final futTableros = _precargarPanelYTableros(
          api,
          clavesHerr,
          arranque,
          abortar,
          alAvanzarBloque: (listos, total) {
            if (abortar() || total <= 0) return;
            final frac = (listos / total).clamp(0.0, 1.0);
            _fijarEtapa('Sincronizando tableros de Mi panel ($listos/$total)…', 0.16 + frac * 0.26);
          },
        );
        final futAgenda = () async {
          try {
            await AgendaOffline.instancia.sincronizarDesdeServidor(api, uid, local: local);
          } on ApiError catch (e) {
            if (e.sinRed) _cancelado = true;
          } catch (_) {}
        }();
        final futPos = _precargarPos(api, uid, abortar);

        final resRapidos = await Future.wait<dynamic>([futTableros, futAgenda, futPos]);
        tablerosOk = resRapidos[0] as int;
        if (abortar()) return;

        // 3. Ruta del día + clientes + cartera de cobros en paralelo acotado.
        _fijarEtapa('Sincronizando clientes, ruta y facturas por cobrar…', 0.44);
        await Future.wait<void>([
          () async {
            try {
              final resRuta = await VisitasOffline.instancia.prepararRutaOffline(
                api,
                usuarioId: uid,
                alProgreso: (etapa, actual, total) {
                  if (abortar()) return;
                  final frac = total > 0 ? (actual / total).clamp(0.0, 1.0) : 0.0;
                  _fijarEtapa(etapa, 0.44 + frac * 0.16);
                },
                cancelado: abortar,
              );
              rutaLista = resRuta.clientes > 0 || resRuta.tienePlantilla;
              await Future.wait([
                for (final filtro in const ['en_curso', 'todos'])
                  () async {
                    if (abortar()) return;
                    try {
                      await api.get('/rutas/chat/mis-pedidos', query: {'filtro': filtro});
                    } on ApiError catch (e) {
                      if (e.sinRed) _cancelado = true;
                    } catch (_) {}
                  }(),
                () async {
                  if (abortar()) return;
                  try {
                    await api.get('/rutas/chat/cliente-nuevo/datos');
                  } on ApiError catch (e) {
                    if (e.sinRed) _cancelado = true;
                  } catch (_) {}
                }(),
              ]);
            } on ApiError catch (e) {
              if (e.sinRed) _cancelado = true;
            } catch (_) {}
          }(),
          () async {
            try {
              cobrosOk = await CobrosOffline.instancia.prepararCarteraOffline(
                api,
                usuarioId: uid,
                cancelado: abortar,
              );
            } on ApiError catch (e) {
              if (e.sinRed) _cancelado = true;
            } catch (_) {}
          }(),
        ]);
        if (abortar()) return;

        await local.guardar('u${uid}_off_sync_rapido_en', ahora().toIso8601String());
      }

      // 4. Catálogo completo (2 almacenes en paralelo) + pool deduplicado de fotos (6 en paralelo).
      {
        final locIds = await _descubrirAlmacenes(api);
        if (abortar()) return;

        if (locIds.isNotEmpty) {
          final resumenesPrevios = await CatalogoOffline.instancia.listarResumenes(uid);
          final faltaAlguno = locIds.any((id) => !resumenesPrevios.containsKey(id));
          final fotosIncompletas = locIds.any((id) => resumenesPrevios[id]?.fotosCortadasPorRed == true);

          if (catalogoVencido || faltaAlguno) {
            _fijarEtapa('Descargando almacenes del catálogo (0/${locIds.length})…', 0.64);
            final resCat = await CatalogoOffline.instancia.descargarTodos(
              api,
              usuarioId: uid,
              locationIds: locIds,
              incluirFotos: false,
              maxAlmacenesConcurrentes: 2,
              cancelador: _canceladorCatalogo,
              alProgreso: (p) {
                if (abortar()) return;
                final av = p.progresoBarra;
                final nombre = p.nombreAlmacen.isEmpty ? 'Catálogo' : p.nombreAlmacen;
                final prefijo = p.totalAlmacenes > 1 ? 'Almacén ${p.almacenActual}/${p.totalAlmacenes} · ' : '';
                _fijarEtapa('$prefijo$nombre: ${p.detalle}', 0.64 + av * 0.19);
              },
            );
            almacenesOk = resCat.length;
            await local.guardar('u${uid}_off_sync_catalogo_en', ahora().toIso8601String());
          } else {
            almacenesOk = locIds.length;
          }

          if (abortar()) return;

          if (catalogoVencido || faltaAlguno || fotosIncompletas) {
            _fijarEtapa('Verificando fotos nuevas del catálogo…', 0.84);
            await CatalogoOffline.instancia.descargarFotosDeAlmacenes(
              api,
              usuarioId: uid,
              locationIds: locIds,
              maxConcurrentes: 6,
              cancelador: _canceladorCatalogo,
              alProgreso: (p) {
                if (abortar()) return;
                final sub = p.progresoBarra;
                final faltan = (p.total - p.actual).clamp(0, p.total);
                final sufijo = p.total > 0
                    ? (faltan > 0 ? ' (${p.actual}/${p.total} · faltan $faltan)' : ' (${p.actual}/${p.total})')
                    : '';
                _fijarEtapa('Fotos del catálogo$sufijo', 0.84 + sub * 0.15);
              },
            );
            final actualizados = await CatalogoOffline.instancia.listarResumenes(uid);
            for (final id in locIds) {
              fotosOk += actualizados[id]?.totalFotos ?? 0;
            }
          }
        }
      }

      if (abortar()) return;

      final partes = <String>[
        if (almacenesOk > 0) '$almacenesOk ${almacenesOk == 1 ? 'almacén' : 'almacenes'}',
        if (rutaLista) 'ruta y clientes',
        if (cobrosOk > 0) 'cobros',
        if (tablerosOk > 0) '$tablerosOk ${tablerosOk == 1 ? 'tablero' : 'tableros'}',
        if (fotosOk > 0) '$fotosOk fotos',
      ];
      final resumenTxt = partes.isEmpty ? 'Menús y datos al día' : 'Listo: ${partes.join(' · ')}';
      final ts = ahora().toIso8601String();
      _usuarioResumen = uid;
      ultimaSincronizacionIso = ts;
      ultimoResumen = resumenTxt;
      await local.guardar('u${uid}_off_sync_en', ts);
      await local.guardar('u${uid}_off_sync_resumen', resumenTxt);
      if (turnoProgramado != null) {
        await local.guardar('u${uid}_off_sync_turno_auto', turnoProgramado);
      }
      if (turnoProgramado == null || turnoProgramado.endsWith('_01')) {
        unawaited(Borrador.limpiarVencidos(local: local, ahora: ahora));
      }
    } on DescargaCatalogoCancelada {
      // Cancelado por cambio a datos móviles o por el usuario.
    } on ApiError catch (e) {
      if (forzar && !e.sinRed) {
        ultimoError = e.mensaje;
      }
    } catch (_) {
      if (forzar) {
        ultimoError = 'No se pudo completar toda la descarga.';
      }
    } finally {
      _quitarEscuchaWifi?.call();
      _quitarEscuchaWifi = null;
      _canceladorCatalogo = null;
      descargando = false;
      etapaActual = '';
      progreso = null;
      unawaited(DescargaSegundoPlano.instancia.terminar());
      notifyListeners();
    }
  }

  void _fijarEtapa(String texto, double p) {
    final candidato = p.clamp(0.0, 0.995);
    final previo = progreso ?? 0.0;
    final acotado = candidato < previo ? previo : candidato;
    etapaActual = texto;
    progreso = acotado;
    notifyListeners();
    unawaited(DescargaSegundoPlano.instancia.actualizar(detalle: texto, progreso: acotado));
  }

  static bool _tieneAlguna(Set<String> tiene, Set<String> buscadas) => buscadas.any(tiene.contains);

  static Future<void> _correrEnLotes<T>(
    Iterable<T> elementos,
    int concurrencia,
    bool Function() abortar,
    Future<void> Function(T item) accion,
  ) async {
    final lista = elementos.toList();
    if (lista.isEmpty) return;
    final paso = concurrencia < 1 ? 1 : concurrencia;
    for (var i = 0; i < lista.length; i += paso) {
      if (abortar()) return;
      final fin = (i + paso).clamp(0, lista.length);
      await Future.wait([
        for (var j = i; j < fin; j++) accion(lista[j]),
      ]);
    }
  }

  Future<Set<String>> _herramientasConocidas(
    AlmacenLocal local,
    int uid,
    Arranque arranque, {
    ChatsEstado? chats,
  }) async {
    final res = <String>{
      for (final c in arranque.herramientasPropias)
        if (c.trim().isNotEmpty) c.trim(),
    };
    final clavesJson = <String>[
      'u${uid}_herramientas_base',
      if (chats != null)
        for (final c in chats.conversaciones.where((x) => !x.archivado).take(20)) ...[
          'u${uid}_herramientas_${c.id}',
          'u${uid}_herramientas_conv_${c.id}',
        ],
    ];
    for (final k in clavesJson) {
      try {
        final raw = await local.leer(k);
        if (raw != null && raw.isNotEmpty) {
          final h = HerramientasDelChat.fromJson(jsonDecode(raw));
          for (final item in h.lista) {
            final clave = aTexto(item['clave']).trim();
            if (clave.isNotEmpty) res.add(clave);
          }
        }
      } catch (_) {}
    }
    return res;
  }

  Future<void> _precargarChatsYFichas(
    Api api,
    AlmacenLocal local,
    int uid,
    ChatsEstado chats,
    bool Function() abortar,
  ) async {
    final elegidos = <Conversacion>[
      ...chats.conversaciones.where((c) => !c.archivado && c.esPropia),
      ...chats.conversaciones.where((c) => !c.archivado && !c.esPropia && c.favorito),
      ...chats.conversaciones.where((c) => !c.archivado && !c.esPropia && !c.favorito),
    ].take(6).toList();

    final mensajesPorChat = <int, List<Mensaje>>{};
    final faltanMensajes = <Conversacion>[];

    for (final c in elegidos) {
      final claveConv = 'u${uid}_conv_${c.id}';
      final raw = await local.leer(claveConv);
      if (raw != null && raw.isNotEmpty) {
        try {
          final dec = jsonDecode(raw);
          if (dec is List) {
            final lista = dec.whereType<Map<String, dynamic>>().map(Mensaje.fromJson).toList();
            if (lista.isNotEmpty) {
              mensajesPorChat[c.id] = lista;
              continue;
            }
          }
        } catch (_) {}
      }
      if (chats.abierta?.id != c.id) faltanMensajes.add(c);
    }

    await _correrEnLotes<Conversacion>(faltanMensajes, 3, abortar, (c) async {
      try {
        final r = await api.get('/ajax/mensajes', query: {'conv': '${c.id}', 'limite': '40'});
        if (abortar()) return;
        final llegados = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
        if (llegados.isNotEmpty) {
          mensajesPorChat[c.id] = llegados;
          final vr = aBool(r['mi_vista_restringida']);
          final ed = aInt(r['ediciones']);
          await local.guardar('u${uid}_conv_${c.id}', jsonEncode(llegados.map((m) => m.toJson()).toList()));
          await local.guardar('u${uid}_conv_${c.id}_vr', vr ? '1' : '0');
          if (r.containsKey('ediciones')) await local.guardar('u${uid}_conv_${c.id}_ed', '$ed');
        }
      } on ApiError catch (e) {
        if (e.sinRed) _cancelado = true;
      } catch (_) {}
    });

    final fichas = <({String ruta, Map<String, String> query})>[];
    final vistos = <String>{};
    final idsSolicitudDeuda = <int>{};
    final idsOlvidoMarca = <int>{};

    for (final c in elegidos) {
      final listaMensajes = mensajesPorChat[c.id] ?? const <Mensaje>[];
      for (final m in listaMensajes.reversed) {
        final f = m.accion;
        if (m.esEliminado || m.esProvisional || m.id <= 0 || f == null) continue;
        final tipo = tipoDeFicha(f);
        String? ruta;
        Map<String, String>? query;
        switch (tipo) {
          case TipoFicha.pedido:
          case TipoFicha.despachoRuta:
            if (aBool(f.snapshot['inhabilitada'])) continue;
            ruta = '/ajax/pedido';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.cotizacion:
            ruta = '/ajax/cotizacion';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.visita:
            ruta = '/ajax/visita';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.tramite:
            ruta = '/ajax/ficha_info';
            query = {'mensaje_id': '${m.id}'};
          case TipoFicha.cobro:
            final cid = aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;
            if (cid <= 0) continue;
            ruta = '/ajax/cobro';
            query = {'accion': 'detalle', 'id': '$cid'};
          case TipoFicha.verificacionPagoTienda:
            final vid = aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;
            if (vid <= 0) continue;
            ruta = '/mi-panel/verificacion-pagos-tienda/$vid/detalle';
            query = const {};
          case TipoFicha.solicitudDeuda:
            final sdid = aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;
            if (sdid > 0 && idsSolicitudDeuda.length < 40) idsSolicitudDeuda.add(sdid);
            continue;
          case TipoFicha.olvidoMarca:
            final omid = aInt(f.snapshot['id']) > 0 ? aInt(f.snapshot['id']) : f.entidadId;
            if (omid > 0 && idsOlvidoMarca.length < 40) idsOlvidoMarca.add(omid);
            continue;
          default:
            continue;
        }
        final k = '$ruta:${query.values.join(',')}';
        if (vistos.add(k)) {
          fichas.add((ruta: ruta, query: query));
          if (fichas.length >= 20) break;
        }
      }
      if (fichas.length >= 20) break;
    }

    if (idsSolicitudDeuda.isNotEmpty) {
      final ordenados = idsSolicitudDeuda.toList()..sort();
      fichas.add((ruta: '/solicitudes-deuda/estado-lote', query: {'ids': ordenados.join(',')}));
    }
    if (idsOlvidoMarca.isNotEmpty) {
      final ordenados = idsOlvidoMarca.toList()..sort();
      fichas.add((ruta: '/olvido-marca/estado-lote', query: {'ids': ordenados.join(',')}));
    }

    await _correrEnLotes<({String ruta, Map<String, String> query})>(fichas, 4, abortar, (f) async {
      final q = f.query.isEmpty ? null : f.query;
      if (await api.tieneCache(f.ruta, query: q)) return;
      try {
        await api.get(f.ruta, query: q);
      } on ApiError catch (e) {
        if (e.sinRed) _cancelado = true;
      } catch (_) {}
    });
  }

  Future<int> _precargarPanelYTableros(
    Api api,
    Set<String> clavesHerr,
    Arranque arranque,
    bool Function() abortar, {
    void Function(int listos, int total)? alAvanzarBloque,
  }) async {
    final esAdmin = arranque.admin;
    var count = 0;
    MiPanel? panel;
    try {
      final r = exigirExito(await api.get('/mi-panel/datos'));
      panel = MiPanel.fromJson(r);
      count++;
    } on ApiError catch (e) {
      if (e.sinRed) {
        _cancelado = true;
        return count;
      }
    } catch (_) {}
    if (panel == null || abortar()) return count;

    final p = panel;
    final sem = _SemaforoLiviano(4);

    Future<Map<String, dynamic>?> pedirSeguro(String ruta, {Map<String, String>? query, bool soloSiFalta = false}) async {
      if (abortar()) return null;
      return sem.ejecutar(() async {
        if (abortar()) return null;
        if (soloSiFalta && await api.tieneCache(ruta, query: query)) {
          return api.leerCache(ruta, query: query);
        }
        try {
          return exigirExito(await api.get(ruta, query: query));
        } on ApiError catch (e) {
          if (e.sinRed) _cancelado = true;
          return null;
        } catch (_) {
          return null;
        }
      });
    }

    final bloques = <Future<void>>[];

    // 0. Rutas activas del chofer + datos de «Nuevo cliente» para prospectar o entregar sin señal en la calle.
    bloques.add(() async {
      final resMias = await Future.wait([
        pedirSeguro('/mi-panel/rutas/mias'),
        pedirSeguro('/rutas/chat/cliente-nuevo/datos'),
      ]);
      final rMias = resMias[0];
      if (rMias == null || abortar()) return;
      final idsRutas = <int>{};
      for (final r in aListaDeMapas(rMias['rutas'])) {
        final rid = aInt(r['id']);
        final est = aTexto(r['estado']);
        if (rid > 0 && est != 'terminada') idsRutas.add(rid);
      }
      await Future.wait([
        for (final rid in idsRutas.take(6)) pedirSeguro('/mi-panel/rutas/$rid', soloSiFalta: true),
      ]);
    }());

    // A. Pedidos completos de Mi panel (alcances + estados base + fichas completas de pedidos).
    if (p.ve('pedidos')) {
      bloques.add(() async {
        final idsPedidos = <int>{for (final x in p.pedidos) if (x.id > 0) x.id};
        final consultasAlcance = <Map<String, String>>[
          {'alcance': 'mios', 'estado': p.estado, 'periodo': p.periodo},
          if (p.estado != 'todos') {'alcance': 'mios', 'estado': 'todos', 'periodo': p.periodo},
          if (aBool(p.filtros['equipo'])) ...[
            {'alcance': 'equipo', 'estado': 'todos', 'periodo': p.periodo},
            if (p.estado != 'todos') {'alcance': 'equipo', 'estado': p.estado, 'periodo': p.periodo},
          ],
          if (aBool(p.filtros['bandeja'])) {'alcance': 'por_hacer', 'estado': p.estado, 'periodo': p.periodo},
        ];
        await Future.wait([
          for (final q in consultasAlcance)
            () async {
              final rp = await pedirSeguro('/mi-panel/datos', query: q);
              if (rp == null) return;
              final sub = MiPanel.fromJson(rp);
              for (final ped in sub.pedidos) {
                if (ped.id > 0) idsPedidos.add(ped.id);
              }
            }(),
        ]);
        await Future.wait([
          for (final pid in idsPedidos.take(24))
            pedirSeguro('/ajax/pedido', query: {'pedido_id': '$pid', 'conv': '${p.convPropia}'}, soloSiFalta: true),
        ]);
      }());
    }

    // B. Metas y logros completo (período actual + anterior + comisiones + venta de filtros + Meta de la tienda).
    if (p.puedeMetas) {
      bloques.add(() async {
        final ini = await pedirSeguro('/mi-panel/metas/inicio');
        if (ini == null || abortar()) return;
        count++;
        final periodos = aListaDeMapas(ini['periodos']);
        final yo = aInt(ini['yo']);
        final vend = aInt(ini['inicial']) > 0 ? aInt(ini['inicial']) : yo;
        final clavesPer = [
          for (final per in periodos.take(2))
            if (aTexto(per['clave']).isNotEmpty) aTexto(per['clave']),
        ];
        final vendedores = <int>{if (vend > 0) vend, if (yo > 0) yo};
        await Future.wait([
          for (final v in vendedores)
            for (final per in (clavesPer.isEmpty ? const [''] : clavesPer))
              pedirSeguro('/mi-panel/metas/datos', query: {
                'vendedor': '$v',
                if (per.isNotEmpty) 'periodo': per,
              }),
          if (yo > 0)
            for (final per in clavesPer)
              pedirSeguro('/mi-panel/metas/datos', query: {'seccion': 'comisiones', 'cierre': per}),
          if (aBool(ini['filtros']) && aTexto(ini['hoy']).length >= 10)
            pedirSeguro('/mi-panel/metas/filtros', query: {
              'desde': aTexto(ini['hoy']).substring(0, 10),
              'hasta': aTexto(ini['hoy']).substring(0, 10),
            }),
        ]);
      }());
    }

    if (p.metaTiendaFranja || p.ve('meta_tienda')) {
      bloques.add(() async {
        await pedirSeguro('/mi-panel/meta-tienda/resumen');
        final iniMt = await pedirSeguro('/mi-panel/meta-tienda/inicio');
        if (iniMt != null && !abortar()) {
          final perMt = aListaDeMapas(iniMt['periodos']);
          final clavePer = perMt.isNotEmpty ? aTexto(perMt.first['clave']) : '';
          await pedirSeguro('/mi-panel/meta-tienda/datos', query: {
            if (clavePer.isNotEmpty) 'periodo': clavePer,
          });
          count++;
        }
      }());
    }

    // C. Ventas completo (resumen + inicio + Día / Mes / Año + primera página de facturas + detalle de facturas recientes).
    if (p.ve('ventas')) {
      bloques.add(() async {
        final resIni = await Future.wait([
          pedirSeguro('/mi-panel/ventas/resumen'),
          pedirSeguro('/mi-panel/ventas/inicio'),
        ]);
        final iniV = resIni[1];
        if (iniV == null || abortar()) return;
        count++;
        final verFacturas = aBool(iniV['facturas']);
        final idsFactura = <int>{};
        await Future.wait([
          for (final per in const ['dia', 'mes', 'anio'])
            () async {
              final rd = await pedirSeguro('/mi-panel/ventas/datos', query: {'periodo': per});
              if (rd == null || !verFacturas || (per != 'dia' && per != 'mes') || abortar()) return;
              final refPer = aTexto(aMapa(rd['periodo'])['ref']);
              final rf = await pedirSeguro('/mi-panel/ventas/facturas', query: {
                'periodo': per,
                if (refPer.isNotEmpty) 'ref': refPer,
                'pagina': '1',
              });
              // Guarda también sin `ref` para que el alias cruzado de CacheOffline cubra cambios rápidos de pestaña.
              if (refPer.isNotEmpty) {
                await pedirSeguro('/mi-panel/ventas/facturas', query: {'periodo': per, 'pagina': '1'});
              }
              if (per == 'dia' && rf != null) {
                for (final f in aListaDeMapas(rf['facturas']).take(10)) {
                  if (aInt(f['id']) > 0) idsFactura.add(aInt(f['id']));
                }
              }
            }(),
        ]);
        await Future.wait([
          for (final fid in idsFactura) pedirSeguro('/mi-panel/ventas/factura/$fid', soloSiFalta: true),
        ]);
      }());
    }

    // D. Proceso de facturación COMPLETO (todos los pasos, Predespacho, Pedidos + Transferencias, Devoluciones y Rutas).
    if (p.ve('proceso')) {
      bloques.add(() async {
        final iniProc = await pedirSeguro('/mi-panel/proceso/inicio');
        if (iniProc == null || abortar()) return;
        count++;
        final traslados = aBool(iniProc['traslados']);
        final convPropia = aInt(iniProc['conv_propia']) > 0 ? aInt(iniProc['conv_propia']) : p.convPropia;
        final conteosProc = aMapa(iniProc['conteos']);

        final futRutasPanel = iniProc['rutas_panel'] is Map ? pedirSeguro('/mi-panel/rutas/panel') : Future<void>.value();

        final consultasVista = <({String paso, String vista})>[];
        for (final paso in aListaDeMapas(iniProc['pasos'])) {
          final clavePaso = aTexto(paso['clave']);
          if (clavePaso.isEmpty) continue;
          final vistasPaso = aListaDeMapas(paso['vistas']);
          final cPaso = aMapa(conteosProc[clavePaso]);
          final vistasElegidas = <String>{};
          final inicial = _vistaInicialProceso(clavePaso, vistasPaso, cPaso, iniProc['rutas_panel']);
          if (inicial.isNotEmpty && inicial != 'rutas') vistasElegidas.add(inicial);
          for (final v in vistasPaso) {
            final cv = aTexto(v['clave']);
            if (cv.isEmpty || cv == 'rutas') continue;
            final tieneItems = aInt(cPaso[cv]) > 0;
            final esPredespachoClave = clavePaso == 'predespacho' &&
                (cv == 'por_preparar' || cv == 'devueltos' || cv == 'preparados');
            if (tieneItems || esPredespachoClave || vistasElegidas.length < 2) {
              vistasElegidas.add(cv);
            }
          }
          for (final vClave in vistasElegidas) {
            consultasVista.add((paso: clavePaso, vista: vClave));
          }
        }

        // Prioriza predespacho, facturación y verificación para que sus detalles queden siempre en los primeros 32.
        final idsPrioritarios = <({int id, bool esTraslado})>[];
        final idsSecundarios = <({int id, bool esTraslado})>[];
        final vistosDetalle = <String>{};

        await Future.wait([
          futRutasPanel,
          for (final cv in consultasVista)
            () async {
              final rd = await pedirSeguro('/mi-panel/proceso/datos', query: {
                'paso': cv.paso,
                'vista': cv.vista,
                'desde': '0',
                'periodo': 'todo',
                if (traslados && cv.paso != 'cotizaciones') 'clase': 'todos',
              });
              if (rd == null) return;
              final prioritario = const {'predespacho', 'facturacion', 'verificacion', 'solicitados'}.contains(cv.paso);
              for (final item in aListaDeMapas(rd['pedidos'])) {
                final clase = aTexto(item['clase']);
                if (clase == 'cotizacion') continue;
                final id = aInt(item['id']);
                if (id <= 0) continue;
                final esTr = clase == 'traslado';
                if (vistosDetalle.add('${esTr ? 'tr' : 'ped'}:$id')) {
                  (prioritario ? idsPrioritarios : idsSecundarios).add((id: id, esTraslado: esTr));
                }
              }
            }(),
        ]);

        final detalles = [...idsPrioritarios, ...idsSecundarios].take(32).toList();
        await Future.wait([
          for (final det in detalles) ...[
            pedirSeguro('/mi-panel/proceso/${det.id}', soloSiFalta: true),
            if (!det.esTraslado)
              pedirSeguro('/ajax/pedido', query: {'pedido_id': '${det.id}', 'conv': '$convPropia'}, soloSiFalta: true),
          ],
        ]);

        final dev = aMapa(iniProc['devoluciones']);
        if (dev.isNotEmpty && !abortar()) {
          final vDev = _vistaInicialDevoluciones(dev);
          if (vDev.isNotEmpty) {
            await pedirSeguro('/mi-panel/proceso/devoluciones/datos', query: {
              'vista': vDev,
              'desde': '0',
              'periodo': 'todo',
            });
          }
        }
      }());
    }

    // E. TECNOGHM (para vendedores Tecno y panel consolidado).
    if (arranque.esVendedorTecno || arranque.puedePanelTecno || p.tecnoSolo) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/tecno/resumen'),
          pedirSeguro('/tecno/comisiones'),
          pedirSeguro('/tecno/ventas'),
          pedirSeguro('/tecno/estadisticas'),
          pedirSeguro('/tecno/catalogo'),
        ]);
        count++;
      }());
    }

    // F. Conteo de inventario.
    final usaConteo = esAdmin || p.ve('conteo') || clavesHerr.contains('conteo_inventario');
    if (usaConteo) {
      bloques.add(() async {
        final idsConteo = <int>{};
        final rHerr = await pedirSeguro('/mi-panel/conteo-inventario');
        if (rHerr != null) {
          for (final c in aListaDeMapas(rHerr['abiertos'])) {
            if (aInt(c['id']) > 0) idsConteo.add(aInt(c['id']));
          }
          for (final c in aListaDeMapas(rHerr['de_otros'])) {
            if (aInt(c['id']) > 0) idsConteo.add(aInt(c['id']));
          }
        }
        if (p.ve('conteo') && !abortar()) {
          final rIni = await pedirSeguro('/mi-panel/conteos/inicio');
          if (rIni != null) {
            count++;
            for (final it in aListaDeMapas(rIni['items'])) {
              if (aInt(it['id']) > 0 && idsConteo.length < 10) idsConteo.add(aInt(it['id']));
            }
            final conteosTabs = aMapa(rIni['conteos']);
            final vistaActual = aTexto(rIni['vista']);
            await Future.wait([
              for (final v in aListaDeMapas(rIni['vistas']))
                () async {
                  final cv = aTexto(v['clave']);
                  if (cv.isEmpty) return;
                  if (aInt(conteosTabs[cv]) <= 0 && cv != 'contando' && cv != vistaActual) return;
                  final rd = await pedirSeguro('/mi-panel/conteos/datos', query: {'vista': cv});
                  if (rd != null) {
                    for (final it in aListaDeMapas(rd['items'])) {
                      if (aInt(it['id']) > 0 && idsConteo.length < 10) idsConteo.add(aInt(it['id']));
                    }
                  }
                }(),
            ]);
          }
        }
        await Future.wait([
          pedirSeguro('/mi-panel/conteos/contar'),
          pedirSeguro('/mi-panel/conteos/contar', query: const {'especifico': '1'}),
          for (final cid in idsConteo.take(8)) ...[
            pedirSeguro('/mi-panel/conteos/$cid', soloSiFalta: true),
            pedirSeguro('/mi-panel/conteos/contar/$cid', soloSiFalta: true),
          ],
        ]);
      }());
    }

    // G. Control diario de vehículos y flota.
    final usaVehiculos = esAdmin ||
        p.ve('checkin_diario') ||
        p.ve('vehiculos') ||
        _tieneAlguna(clavesHerr, const {'checkin_diario', 'checkin_vehiculos'});
    if (usaVehiculos) {
      bloques.add(() async {
        final futCdBase = pedirSeguro('/checkin-diario/inicio', query: const {'conv': '0'});
        if (p.ve('checkin_diario')) {
          final iniCd = await pedirSeguro('/mi-panel/checkin-diario/inicio');
          if (iniCd != null) {
            count++;
            final hoyCd = aTexto(iniCd['hoy']).trim();
            await Future.wait([
              pedirSeguro('/mi-panel/checkin-diario/bitacora', query: hoyCd.isNotEmpty ? {'fecha': hoyCd} : null),
              if (hoyCd.isNotEmpty) pedirSeguro('/mi-panel/checkin-diario/bitacora'),
              pedirSeguro('/mi-panel/checkin-diario/dia', query: hoyCd.isNotEmpty ? {'fecha': hoyCd} : null),
              if (hoyCd.isNotEmpty)
                pedirSeguro('/mi-panel/checkin-diario/datos', query: {'desde': hoyCd, 'hasta': hoyCd, 'vehiculo': '0'}),
              pedirSeguro('/mi-panel/checkin-diario/avisos'),
            ]);
          }
        }
        if (p.ve('vehiculos')) {
          await Future.wait([
            pedirSeguro('/mi-panel/vehiculos/inicio'),
            pedirSeguro('/mi-panel/vehiculos/flota'),
          ]);
          count++;
        }
        await futCdBase;
      }());
    }

    // H. Cashea y tableros operativos recientes.
    if (p.ve('cashea')) {
      bloques.add(() async {
        final resCz = await Future.wait([
          pedirSeguro('/mi-panel/cashea/resumen'),
          pedirSeguro('/mi-panel/cashea/inicio'),
        ]);
        final ini = resCz[1];
        if (ini != null) {
          final hoy = aTexto(ini['hoy']).trim();
          await pedirSeguro('/mi-panel/cashea/datos', query: {
            'periodo': 'semana',
            if (hoy.isNotEmpty) 'ref': hoy.length >= 10 ? hoy.substring(0, 10) : hoy,
          });
          count++;
        }
      }());
    }

    if (p.ve('deudas_colaboradores')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/deudas-colaboradores/resumen'),
          pedirSeguro('/mi-panel/deudas-colaboradores/datos'),
        ]);
      }());
    }

    if (p.ve('verificacion_pagos_tienda')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/verificacion-pagos-tienda/resumen'),
          pedirSeguro('/mi-panel/verificacion-pagos-tienda/datos'),
        ]);
      }());
    }

    if (p.ve('entregas_ghm')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/entregas-ghm/resumen'),
          pedirSeguro('/mi-panel/entregas-ghm/lista'),
        ]);
      }());
    }

    if (p.ve('solicitudes_deuda') || clavesHerr.contains('solicitud_deuda')) {
      bloques.add(() async {
        await Future.wait([
          if (p.ve('solicitudes_deuda')) pedirSeguro('/mi-panel/solicitudes-deuda/resumen'),
          if (p.ve('solicitudes_deuda'))
            pedirSeguro('/solicitudes-deuda/datos', query: const {'estado': 'todos'}),
          pedirSeguro('/solicitudes-deuda/datos', query: const {'estado': 'pendiente'}),
        ]);
        if (p.ve('solicitudes_deuda')) count++;
      }());
    }

    if (p.ve('revision_gratis') || clavesHerr.contains('revision_gratis')) {
      bloques.add(() async {
        await Future.wait([
          if (clavesHerr.contains('revision_gratis') || p.ve('revision_gratis'))
            pedirSeguro('/revision-gratis/inicio'),
          if (p.ve('revision_gratis')) ...[
            pedirSeguro('/mi-panel/revision-gratis/inicio'),
            pedirSeguro('/mi-panel/revision-gratis/datos', query: const {'periodo': 'mes'}),
            pedirSeguro('/mi-panel/revision-gratis/por-contactar', query: const {'desde': '0'}),
            pedirSeguro('/mi-panel/revision-gratis/sugerencias', query: const {'desde': '0'}),
            pedirSeguro('/mi-panel/revision-gratis/pedidos', query: const {'desde': '0'}),
            pedirSeguro('/mi-panel/revision-gratis/carros-nuevos', query: const {'periodo': 'todos', 'desde': '0'}),
            pedirSeguro('/mi-panel/revision-gratis/ingresos', query: const {'periodo': 'mes', 'tipo': 'todos', 'desde': '0'}),
            pedirSeguro('/mi-panel/revision-gratis/visitas', query: const {'pagina': '1'}),
          ],
        ]);
        if (p.ve('revision_gratis')) count++;
      }());
    }

    if (clavesHerr.contains('olvido_marca')) {
      bloques.add(() async {
        await pedirSeguro('/olvido-marca/datos');
      }());
    }

    // I. Resto de módulos de Mi panel visibles para el usuario (Tareas, Observaciones, Planificación, Prospectos,
    // Traslados, Flujo de caja, Egresos, Asistencias, Visitas, Colaboradores, Inventario y Descuentos).
    if (p.ve('tareas')) {
      bloques.add(() async {
        if (await pedirSeguro('/mi-panel/tareas') != null) count++;
      }());
    }

    if (p.ve('observaciones')) {
      bloques.add(() async {
        if (await pedirSeguro('/mi-panel/observaciones') != null) count++;
      }());
    }

    if (p.ve('planificacion_diaria') || clavesHerr.contains('planificacion_diaria')) {
      bloques.add(() async {
        await Future.wait([
          if (p.ve('planificacion_diaria')) pedirSeguro('/mi-panel/planificacion-diaria/resumen'),
          if (p.ve('planificacion_diaria')) pedirSeguro('/mi-panel/planificacion-diaria/datos'),
          pedirSeguro('/planificacion-diaria/inicio'),
        ]);
        count++;
      }());
    }

    if (clavesHerr.contains('planificacion')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/planificacion/chat/inicio'),
          pedirSeguro('/planificacion/chat/datos'),
        ]);
      }());
    }

    if (p.ve('prospectos')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/prospectos/inicio'),
          pedirSeguro('/mi-panel/prospectos/lista'),
        ]);
        count++;
      }());
    }

    if (p.ve('traslados')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/traslados/inicio'),
          pedirSeguro('/mi-panel/traslados/datos'),
        ]);
        count++;
      }());
    }

    if (p.ve('flujo_caja')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/flujo-caja/resumen'),
          pedirSeguro('/mi-panel/flujo-caja/inicio'),
          pedirSeguro('/mi-panel/flujo-caja/datos'),
        ]);
        count++;
      }());
    }

    if (p.ve('egresos')) {
      bloques.add(() async {
        if (await pedirSeguro('/mi-panel/egresos') != null) count++;
      }());
    }

    if (p.ve('asistencias')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/asistencias/resumen'),
          pedirSeguro('/mi-panel/asistencias/datos'),
        ]);
        count++;
      }());
    }

    if (p.ve('visitas')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/visitas/resumen'),
          pedirSeguro('/mi-panel/visitas/inicio'),
          pedirSeguro('/mi-panel/visitas/datos'),
        ]);
        count++;
      }());
    }

    if (p.ve('colaboradores')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/colaboradores/resumen'),
          pedirSeguro('/mi-panel/colaboradores/lista'),
        ]);
        count++;
      }());
    }

    if (p.ve('carga')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/inventario/carga/inicio'),
          pedirSeguro('/mi-panel/inventario/carga/datos'),
        ]);
      }());
    }

    if (p.ve('descarga')) {
      bloques.add(() async {
        await Future.wait([
          pedirSeguro('/mi-panel/inventario/descarga/inicio'),
          pedirSeguro('/mi-panel/inventario/descarga/datos'),
        ]);
      }());
    }

    if (p.ve('descuentos') || clavesHerr.contains('descuento')) {
      bloques.add(() async {
        await pedirSeguro('/descuento/clientes', soloSiFalta: true);
      }());
    }

    if (bloques.isNotEmpty) {
      var terminados = 0;
      final totalBloques = bloques.length;
      await Future.wait([
        for (final b in bloques)
          b.whenComplete(() {
            terminados++;
            alAvanzarBloque?.call(terminados, totalBloques);
          }),
      ]);
    }
    return count;
  }

  static String _vistaInicialProceso(
    String clave,
    List<Map<String, dynamic>> todas,
    Map<String, dynamic> c,
    dynamic panelRutas,
  ) {
    var vistas = todas;
    if (clave == 'ruta' && panelRutas is Map) {
      final dejar = ((panelRutas['vistas'] as List?) ?? const []).map((v) => '$v').toSet();
      vistas = [
        {'clave': 'rutas', 'nombre': 'Rutas'},
        ...todas.where((v) => dejar.contains(aTexto(v['clave']))),
      ];
    }
    if (vistas.isEmpty) return '';
    bool tiene(String k) => vistas.any((v) => aTexto(v['clave']) == k);
    if (clave == 'facturacion' && aInt(c['por_facturar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) {
      return 'devueltos';
    }
    if (clave == 'predespacho' && aInt(c['por_preparar']) == 0 && aInt(c['devueltos']) > 0 && tiene('devueltos')) {
      return 'devueltos';
    }
    if (clave == 'verificacion' && aInt(c['por_verificar']) == 0 && aInt(c['por_asignar']) > 0 && tiene('por_asignar')) {
      return 'por_asignar';
    }
    return aTexto(vistas.first['clave']);
  }

  static String _vistaInicialDevoluciones(Map<String, dynamic> dev) {
    final vistas = aListaDeMapas(dev['vistas']);
    if (vistas.isEmpty) return '';
    final mias = aMapa(dev['mias']);
    final conteos = aMapa(dev['conteos']);
    for (final v in vistas) {
      if (aInt(mias[aTexto(v['clave'])]) > 0) return aTexto(v['clave']);
    }
    for (final v in vistas) {
      if (!aBool(v['hecho']) && aInt(conteos[aTexto(v['clave'])]) > 0) return aTexto(v['clave']);
    }
    return aTexto(vistas.first['clave']);
  }

  Future<void> _precargarPos(Api api, int uid, bool Function() abortar) async {
    final ubicacionesClientes = <int>{};
    await Future.wait([
      for (final tipo in const ['pedido', 'cotizacion'])
        () async {
          if (abortar()) return;
          try {
            final r = exigirExito(await api.get('/pos/inicio', query: {'tipo': tipo}));
            await PosOffline.guardarInicioCache(uid, tipo, r);
            final principal = aInt(r['ubicacion']);
            if (principal > 0) ubicacionesClientes.add(principal);
            for (final u in aListaDeMapas(r['ubicaciones'])) {
              final id = aInt(u['id']);
              if (id > 0) ubicacionesClientes.add(id);
            }
          } on ApiError catch (e) {
            if (e.sinRed) _cancelado = true;
          } catch (_) {}
        }(),
    ]);
    await _correrEnLotes<int>(ubicacionesClientes, 3, abortar, (locId) async {
      try {
        final r = exigirExito(await api.get('/pos/clientes', query: {'q': '', 'ubicacion': '$locId'}));
        final lista = aListaDeMapas(r['clientes']);
        if (lista.isNotEmpty) await PosOffline.guardarClientesCache(uid, locId, lista);
      } on ApiError catch (e) {
        if (e.sinRed) _cancelado = true;
      } catch (_) {}
    });
  }

  Future<List<int>> _descubrirAlmacenes(Api api) async {
    try {
      final ini = exigirExito(await api.get('/catalogo/inicio'));
      final ids = <int>[];
      for (final u in aListaDeMapas(ini['ubicaciones'])) {
        final id = aInt(u['id']);
        if (id > 0 && !ids.contains(id)) ids.add(id);
      }
      final def = aInt(ini['location_id']);
      if (ids.isEmpty && def > 0) ids.add(def);
      return ids;
    } on ApiError catch (e) {
      if (e.sinRed) _cancelado = true;
      return const [];
    } catch (_) {
      return const [];
    }
  }
}
