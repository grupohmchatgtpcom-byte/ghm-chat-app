import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'checkin_equipos_estado.dart' show sinAcentos;

// «Vehículos» de Mi panel (app 0.9.18, 4 nov 2026), la página del chat web (`chat/vehiculos_panel.blade.php`): la flota con sus
// avisos, los checkins, la gasolina y el taller. Solo lee: cargar combustible sigue en Control de vehículos. Son los MISMOS
// métodos de `CheckinVehiculosChatController`, con el token (`mi-panel/vehiculos/*`).

const periodosGasolina = [('mes', 'Este mes'), ('mes_pasado', 'Mes pasado'), ('anio', 'Este año'), ('todo', 'Todo')];

class VehiculosPanelEstado extends ChangeNotifier {
  VehiculosPanelEstado(this.api);

  final Api api;

  bool cargando = true;
  String? error;
  bool veTodo = false;
  bool veCheckins = false;
  bool veCombustible = false;
  bool veMantenimiento = false;
  bool puedeHacer = false;

  /// flota | checkins | gasolina | taller
  String tab = 'flota';

  /// La cuenta de la lista de esa pestaña falló.
  bool fallo = false;

  Map<String, dynamic>? resumen;
  List<Map<String, dynamic>>? flota;
  String q = '';

  /// '', `alertas` o un tipo de vehículo.
  String filtro = '';

  /// '', `borrador` o `finalizado`.
  String flujo = '';
  int pagina = 1;
  bool mas = false;
  bool cargandoMas = false;
  List<Map<String, dynamic>>? checkins;
  Map<String, dynamic> cuentas = const {};

  String periodo = 'mes';
  Map<String, dynamic>? gasolina;

  Map<String, dynamic>? taller;

  /// vencido | pendiente | hecho
  String tallerVer = 'vencido';

  int _vez = 0;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Las pestañas que le tocan a quien mira, en el orden de la web.
  List<(String, String)> get pestanas => [
        ('flota', 'Flota'),
        if (veCheckins) ('checkins', 'Checkins'),
        if (veCombustible) ('gasolina', 'Gasolina'),
        if (veMantenimiento) ('taller', 'Taller'),
      ];

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leerInicio(await api.get('/mi-panel/vehiculos/inicio'));
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
      cargando = false;
      _avisar();
      return;
    }
    cargando = false;
    await cargar();
  }

  @visibleForTesting
  void leerInicio(Map<String, dynamic> r) {
    veTodo = aBool(r['ve_todo']);
    veCheckins = aBool(r['ve_checkins']);
    veCombustible = aBool(r['ve_combustible']);
    veMantenimiento = aBool(r['ve_mantenimiento']);
    puedeHacer = aBool(r['puede_hacer']);
  }

  /// La lista de la pestaña que toca, desde el principio.
  Future<void> cargar() async {
    final vez = ++_vez;
    final pestana = tab;
    fallo = false;
    if (pestana == 'checkins') pagina = 1;
    _avisar();
    try {
      final d = await api.get(switch (pestana) {
        'checkins' => '/mi-panel/vehiculos/checkins',
        'gasolina' => '/mi-panel/vehiculos/combustible',
        'taller' => '/mi-panel/vehiculos/mantenimiento',
        _ => '/mi-panel/vehiculos/flota',
      }, query: switch (pestana) {
        'checkins' => {'flujo': flujo, 'pagina': '1'},
        'gasolina' => {'periodo': periodo},
        _ => null,
      });
      if (vez != _vez) return;
      switch (pestana) {
        case 'checkins':
          checkins = aListaDeMapas(d['filas']);
          mas = aBool(d['mas']);
          cuentas = aMapa(d['cuentas']);
        case 'gasolina':
          gasolina = d;
        case 'taller':
          taller = d;
        default:
          resumen = aMapa(d['resumen']);
          flota = aListaDeMapas(d['filas']);
      }
    } on ApiError {
      if (vez != _vez) return;
      fallo = true;
    }
    _avisar();
  }

  void verMas() {
    if (cargandoMas || !mas) return;
    unawaited(_verMas());
  }

  Future<void> _verMas() async {
    final vez = _vez;
    cargandoMas = true;
    _avisar();
    try {
      final d = await api.get('/mi-panel/vehiculos/checkins', query: {'flujo': flujo, 'pagina': '${pagina + 1}'});
      if (vez != _vez) return;
      pagina++;
      checkins = [...?checkins, ...aListaDeMapas(d['filas'])];
      mas = aBool(d['mas']);
    } on ApiError {
      // «Ver más» sigue ahí para volver a intentarlo.
    }
    cargandoMas = false;
    _avisar();
  }

  void cambiarTab(String t) {
    if (tab == t) return;
    tab = t;
    fallo = false;
    unawaited(cargar());
  }

  /// La cifra de «sin firmar» lleva a esa lista.
  void verSinFirmar() {
    flujo = 'borrador';
    checkins = null;
    tab = 'checkins';
    fallo = false;
    unawaited(cargar());
  }

  void filtrarFlujo(String f) {
    flujo = f;
    checkins = null;
    unawaited(cargar());
  }

  void filtrarPeriodo(String p) {
    periodo = p;
    gasolina = null;
    unawaited(cargar());
  }

  void filtrarFlota(String f) {
    filtro = f;
    _avisar();
  }

  void buscar(String t) {
    q = t;
    _avisar();
  }

  void verTaller(String v) {
    tallerVer = v;
    _avisar();
  }

  /// Lo de la flota que pasa los filtros. Se filtra aquí, como la web: la flota entera ya está en el teléfono.
  List<Map<String, dynamic>> get flotaFiltrada {
    final b = sinAcentos(q).trim();
    return [
      for (final v in flota ?? const <Map<String, dynamic>>[])
        if ((filtro != 'alertas' || aListaDeMapas(v['alertas']).isNotEmpty) &&
            (filtro.isEmpty || filtro == 'alertas' || aTexto(v['tipo']) == filtro) &&
            (b.isEmpty || sinAcentos([aTexto(v['placa']), aTexto(v['nombre']), aTexto(v['responsable']), aTexto(v['tipo_nombre']), aTexto(v['color'])].join(' ')).contains(b)))
          v,
    ];
  }

  /// Los tipos que hay en la flota, para sus filtros.
  List<(String, String)> get tiposDeFlota {
    final vistos = <String, String>{};
    for (final v in flota ?? const <Map<String, dynamic>>[]) {
      vistos[aTexto(v['tipo'])] = aTexto(v['tipo_nombre']);
    }
    return [for (final e in vistos.entries) (e.key, e.value)];
  }

  void cerrar() => _cerrado = true;
}
