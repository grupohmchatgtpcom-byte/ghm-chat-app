import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Checkin llaves» de Mi panel (app 0.9.35, 11 nov 2026): las revisiones por paso del proceso (por confirmar, por
// verificar, terminada) y los juegos de llaves (`mi-panel/checkin-llaves/*`).

class CheckinLlavesPanelEstado extends ChangeNotifier {
  CheckinLlavesPanelEstado(this.api);

  final Api api;

  static const _ruta = '/mi-panel/checkin-llaves';

  bool cargando = true;
  String? error;
  bool puedeHacer = false;
  bool puedeGestionar = false;

  /// Ve la lista de revisiones. Sin ella, solo los juegos.
  bool veLista = true;

  /// Los pasos del proceso, en orden: `por_confirmar`, `por_verificar`, `terminada`.
  List<({String clave, String texto})> procesos = const [];

  /// La pestaña «Juegos» en vez de «Revisiones».
  bool enJuegos = false;
  String proceso = '';
  String q = '';

  int pagina = 1;
  bool mas = false;
  List<Map<String, dynamic>> filas = const [];
  Map<String, int>? cuentas;
  int total = 0;
  List<Map<String, dynamic>>? juegos;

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
      leerInicio(await api.get('$_ruta/inicio'));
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
    puedeGestionar = aBool(r['puede_gestionar']);
    veLista = r.containsKey('ve_lista') ? aBool(r['ve_lista']) : true;
    if (!veLista) enJuegos = true;
    procesos = [for (final p in aListaDeMapas(r['procesos'])) (clave: aTexto(p['clave']), texto: aTexto(p['texto']))];
    final c = aMapa(r['cuentas']);
    if (c.isNotEmpty) cuentas = {for (final e in c.entries) e.key: aInt(e.value)};
  }

  /// La lista que toca, desde el principio.
  Future<void> recargar() => enJuegos ? _cargarJuegos() : cargar();

  Future<void> cargar({bool seguir = false}) async {
    final vez = ++_vez;
    cargandoLista = true;
    falloLista = false;
    if (!seguir) pagina = 1;
    _avisar();
    try {
      final d = await api.get('$_ruta/datos', query: {'proceso': proceso, 'q': q, 'pagina': '$pagina'});
      if (vez != _vez) return;
      final nuevas = aListaDeMapas(d['filas']);
      filas = seguir ? [...filas, ...nuevas] : nuevas;
      mas = aBool(d['mas']);
      final c = aMapa(d['cuentas']);
      if (c.isNotEmpty) cuentas = {for (final e in c.entries) e.key: aInt(e.value)};
      total = aInt(d['total']);
    } on ApiError {
      if (vez != _vez) return;
      falloLista = true;
    }
    cargandoLista = false;
    _avisar();
  }

  Future<void> _cargarJuegos() async {
    final vez = ++_vez;
    cargandoLista = true;
    falloLista = false;
    _avisar();
    try {
      final d = await api.get('$_ruta/juegos', query: {'q': q});
      if (vez != _vez) return;
      juegos = aListaDeMapas(d['filas']);
    } on ApiError {
      if (vez != _vez) return;
      falloLista = true;
    }
    cargandoLista = false;
    _avisar();
  }

  /// «Cargar más»: las 30 siguientes.
  void verMas() {
    if (cargandoLista || !mas) return;
    pagina++;
    unawaited(cargar(seguir: true));
  }

  void cambiarLista(bool aJuegos) {
    if (enJuegos == aJuegos || (!aJuegos && !veLista)) return;
    enJuegos = aJuegos;
    q = '';
    unawaited(recargar());
  }

  void filtrarProceso(String p) {
    if (p == proceso) return;
    proceso = p;
    filas = const [];
    unawaited(cargar());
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
