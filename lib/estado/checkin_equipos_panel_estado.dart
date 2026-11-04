import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Checkin equipos» de Mi panel (app 0.9.18, 4 nov 2026), la página del chat web (`chat/checkin_equipos_panel.blade.php`):
// las auditorías por paso del proceso y por tipo, y el inventario para quien lo ve. Son los MISMOS métodos de
// `CheckinEquiposChatController`, con el token (`mi-panel/checkin-equipos/*`).

class CheckinEquiposPanelEstado extends ChangeNotifier {
  CheckinEquiposPanelEstado(this.api);

  final Api api;

  bool cargando = true;
  String? error;
  bool puedeHacer = false;
  bool veEquipos = false;
  bool puedeGestionar = false;

  /// Los pasos del proceso, en orden: `borrador`, `por_confirmar`, `por_verificar`, `terminada`.
  List<({String clave, String texto})> procesos = const [];
  List<({String clave, String nombre})> tipos = const [];

  /// La pestaña «Equipos» en vez de «Auditorías».
  bool enEquipos = false;
  String proceso = '';
  String tipo = '';
  String q = '';

  int pagina = 1;
  bool mas = false;
  List<Map<String, dynamic>> filas = const [];
  Map<String, int>? cuentas;
  int total = 0;
  List<Map<String, dynamic>>? equipos;

  bool cargandoLista = false;
  bool falloLista = false;

  int _vez = 0;
  Timer? _espera;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leerInicio(await api.get('/mi-panel/checkin-equipos/inicio'));
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
      cargando = false;
      _avisar();
      return;
    }
    cargando = false;
    await recargar();
  }

  @visibleForTesting
  void leerInicio(Map<String, dynamic> r) {
    puedeHacer = aBool(r['puede_hacer']);
    veEquipos = aBool(r['ve_equipos']);
    puedeGestionar = aBool(r['puede_gestionar']);
    procesos = [for (final p in aListaDeMapas(r['procesos'])) (clave: aTexto(p['clave']), texto: aTexto(p['texto']))];
    tipos = [for (final t in aListaDeMapas(r['tipos'])) (clave: aTexto(t['clave']), nombre: aTexto(t['nombre']))];
  }

  /// La lista que toca, desde el principio.
  Future<void> recargar() => enEquipos ? _cargarEquipos() : cargar();

  Future<void> cargar({bool seguir = false}) async {
    final vez = ++_vez;
    cargandoLista = true;
    falloLista = false;
    if (!seguir) pagina = 1;
    _avisar();
    try {
      final d = await api.get('/mi-panel/checkin-equipos/datos', query: {'proceso': proceso, 'tipo': tipo, 'q': q, 'pagina': '$pagina'});
      if (vez != _vez) return;
      final nuevas = aListaDeMapas(d['filas']);
      filas = seguir ? [...filas, ...nuevas] : nuevas;
      mas = aBool(d['mas']);
      cuentas = {for (final e in aMapa(d['cuentas']).entries) e.key: aInt(e.value)};
      total = aInt(d['total']);
    } on ApiError {
      if (vez != _vez) return;
      falloLista = true;
    }
    cargandoLista = false;
    _avisar();
  }

  Future<void> _cargarEquipos() async {
    final vez = ++_vez;
    cargandoLista = true;
    falloLista = false;
    _avisar();
    try {
      final d = await api.get('/mi-panel/checkin-equipos/equipos', query: {'tipo': tipo, 'q': q});
      if (vez != _vez) return;
      equipos = aListaDeMapas(d['filas']);
    } on ApiError {
      if (vez != _vez) return;
      falloLista = true;
    }
    cargandoLista = false;
    _avisar();
  }

  void verMas() {
    if (cargandoLista || !mas) return;
    pagina++;
    unawaited(cargar(seguir: true));
  }

  void cambiarLista(bool aEquipos) {
    if (enEquipos == aEquipos) return;
    enEquipos = aEquipos;
    q = '';
    unawaited(recargar());
  }

  void filtrarProceso(String p) {
    proceso = p;
    filas = const [];
    unawaited(cargar());
  }

  void filtrarTipo(String t) {
    tipo = t;
    filas = const [];
    equipos = null;
    unawaited(recargar());
  }

  /// Busca al dejar de teclear.
  void buscar(String t) {
    q = t.trim();
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 280), () => unawaited(recargar()));
  }

  void cerrar() {
    _espera?.cancel();
    _cerrado = true;
  }
}
