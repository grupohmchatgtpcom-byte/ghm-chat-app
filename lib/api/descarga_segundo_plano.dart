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

  bool _escuchando = false;
  VoidCallback? alDetener;
  VoidCallback? alDispararHorario;

  void _asegurarEscucha() {
    if (_escuchando || modoPrueba) return;
    _escuchando = true;
    _canal.setMethodCallHandler((call) async {
      if (call.method == 'detener') {
        alDetener?.call();
      } else if (call.method == 'horario') {
        alDispararHorario?.call();
      }
    });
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
    _ultimoPctEnviado = -1;
    alDetener = null;
    alDispararHorario = null;
  }
}
