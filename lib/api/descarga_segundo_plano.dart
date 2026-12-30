import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Puente con `DescargaOfflineService.kt` (`ghm.chat/descarga_offline`) para mantener viva la descarga
/// del material sin conexión en segundo plano (con notificación de progreso y botón «Detener», como WhatsApp).
class DescargaSegundoPlano {
  DescargaSegundoPlano._();

  static final DescargaSegundoPlano instancia = DescargaSegundoPlano._();

  static const _canal = MethodChannel('ghm.chat/descarga_offline');

  /// En pruebas unitarias evita invocar el canal nativo y registra el estado.
  @visibleForTesting
  bool modoPrueba = false;

  @visibleForTesting
  bool activaEnPrueba = false;

  @visibleForTesting
  String ultimoDetallePrueba = '';

  @visibleForTesting
  int ultimoPorcentajePrueba = -1;

  @visibleForTesting
  bool? ultimoJobRedProgramadoEnPrueba;

  bool _escuchando = false;
  bool? _ultimoJobRedEnviado;
  VoidCallback? alDetener;
  VoidCallback? alDispararHorario;

  /// Callback invocado cuando `SincronizarColasJobService` detecta reconexión con el motor principal aún vivo en RAM.
  /// Devuelve `true` si quedan elementos pendientes sin error (para que `JobScheduler` reintente si volvió a caer la red).
  Future<bool> Function()? alSincronizarColas;

  void _asegurarEscucha() {
    if (_escuchando || modoPrueba) return;
    _escuchando = true;
    _canal.setMethodCallHandler((call) async {
      if (call.method == 'detener') {
        alDetener?.call();
      } else if (call.method == 'horario') {
        alDispararHorario?.call();
      } else if (call.method == 'sincronizarColas') {
        final fn = alSincronizarColas;
        if (fn == null) return false;
        try {
          return await fn();
        } catch (_) {
          return true;
        }
      }
      return null;
    });
  }

  /// Programa o cancela en Android `JobScheduler` (`NETWORK_TYPE_ANY`) el trabajo ligero que vacía las colas offline
  /// apenas regrese cualquier conexión a internet, incluso con la pantalla bloqueada.
  Future<void> programarSincronizacionRed({required bool hayPendientes, bool forzar = false}) async {
    if (!forzar && _ultimoJobRedEnviado == hayPendientes) return;
    _ultimoJobRedEnviado = hayPendientes;
    if (modoPrueba) {
      ultimoJobRedProgramadoEnPrueba = hayPendientes;
      return;
    }
    _asegurarEscucha();
    try {
      await _canal.invokeMethod<void>('programarSyncColas', {'activo': hayPendientes});
    } on MissingPluginException {
      // Fuera de Android (pruebas de escritorio).
    } on PlatformException {
      // Ignorado.
    } catch (_) {}
  }

  Future<void> programarHorario({required bool activo, int desfaseMin = 0}) async {
    if (modoPrueba) return;
    _asegurarEscucha();
    try {
      await _canal.invokeMethod<void>('programarHorario', {
        'activo': activo,
        'desfaseMin': desfaseMin.clamp(0, 12),
      });
    } on MissingPluginException {
      // Fuera de Android.
    } on PlatformException {
      // Ignorado.
    } catch (_) {}
  }

  int _ultimoPctEnviado = -1;

  Future<void> iniciar({
    String titulo = 'Descargando material sin conexión',
    String detalle = 'Preparando datos…',
  }) async {
    _ultimoPctEnviado = -1;
    if (modoPrueba) {
      activaEnPrueba = true;
      ultimoDetallePrueba = detalle;
      ultimoPorcentajePrueba = -1;
      return;
    }
    _asegurarEscucha();
    try {
      await _canal.invokeMethod<void>('iniciar', {
        'titulo': titulo,
        'detalle': detalle,
        'porcentaje': -1,
      });
    } on MissingPluginException {
      // Fuera de Android (pruebas de escritorio).
    } on PlatformException {
      // Ignorado si Android bloquea iniciar FGS en segundo plano.
    } catch (_) {}
  }

  Future<void> actualizar({required String detalle, double? progreso}) async {
    var pct = progreso == null ? -1 : (progreso.clamp(0.0, 1.0) * 100).floor();
    if (pct >= 0 && pct < _ultimoPctEnviado) {
      pct = _ultimoPctEnviado;
    } else if (pct >= 0) {
      _ultimoPctEnviado = pct;
    }
    if (modoPrueba) {
      ultimoDetallePrueba = detalle;
      ultimoPorcentajePrueba = pct;
      return;
    }
    _asegurarEscucha();
    try {
      await _canal.invokeMethod<void>('progreso', {
        'detalle': detalle,
        'porcentaje': pct,
      });
    } on MissingPluginException {
      // Fuera de Android.
    } on PlatformException {
      // Ignorado.
    } catch (_) {}
  }

  Future<void> terminar() async {
    _ultimoPctEnviado = -1;
    if (modoPrueba) {
      activaEnPrueba = false;
      return;
    }
    try {
      await _canal.invokeMethod<void>('terminar');
    } on MissingPluginException {
      // Fuera de Android.
    } on PlatformException {
      // Ignorado.
    } catch (_) {}
  }

  @visibleForTesting
  void reiniciarParaPruebas() {
    modoPrueba = false;
    activaEnPrueba = false;
    ultimoDetallePrueba = '';
    ultimoPorcentajePrueba = -1;
    ultimoJobRedProgramadoEnPrueba = null;
    _ultimoJobRedEnviado = null;
    _ultimoPctEnviado = -1;
    alDetener = null;
    alDispararHorario = null;
    alSincronizarColas = null;
  }
}
