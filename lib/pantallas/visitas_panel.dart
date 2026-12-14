import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import 'mis_clientes.dart';
import 'planificar_rutas.dart';
import 'visita_nueva.dart';
import 'visitas_panel_hojas.dart';

/// Tarjeta «Visitas» en la cuadrícula de Mi panel (`#db_visitas` en `dashboard.blade.php`).
/// Carga `GET /mi-panel/visitas/resumen` aparte (con caché offline) para no demorar el panel.
class BotonVisitasPanel extends StatefulWidget {
  const BotonVisitasPanel({
    super.key,
    required this.api,
    required this.alTocar,
    this.vez,
  });

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonVisitasPanel> createState() => _BotonVisitasPanelState();
}

class _BotonVisitasPanelState extends State<BotonVisitasPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant BotonVisitasPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    if (_resumen == null) {
      final cache = await widget.api.leerCache('/mi-panel/visitas/resumen');
      if (cache != null && mounted && _resumen == null) {
        setState(() => _resumen = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/resumen'));
      if (mounted) setState(() => _resumen = r);
    } catch (_) {
      // Mantiene caché o muestra resumen genérico sin romper Mi panel.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final r = _resumen;
    final mes = r == null ? null : aInt(r['mes']);
    final hoy = r == null ? 0 : aInt(r['hoy']);
    final vend = r == null ? 0 : aInt(r['vendedores_mes']);
    final ger = r == null ? 0 : aInt(r['gerentes_mes']);
    final venc = r == null ? 0 : aInt(r['vencidos_ruta']);
    final sub = r == null ? 'Vendedores, gerentes y rutas' : '$hoy hoy · $vend vend. · $ger ger.';

    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: widget.alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFCCFBF1)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text('📍', style: TextStyle(fontSize: 20)),
                  ),
                  const Spacer(),
                  if (mes != null)
                    Text(
                      '$mes',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: pal.tinta,
                        fontFeatures: fcTabular,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Visitas',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: fcTabular, height: 1.25),
              ),
              if (venc > 0) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    '$venc venc.',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.redInk, fontFeatures: fcTabular),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashboard nativo «Visitas y rutas» en Mi panel (`VisitasChatController`).
class VisitasPanelPantalla extends StatefulWidget {
  const VisitasPanelPantalla({super.key, required this.api});

  final Api api;

  @override
  State<VisitasPanelPantalla> createState() => _VisitasPanelPantallaState();
}

enum _TabVisitas { visitas, equipo, rutas }

class _VisitasPanelPantallaState extends State<VisitasPanelPantalla> {
  static const _filtroTitulos = <String, String>{
    'todos': 'Últimos visitados',
    'ultimos_clientes': 'Última visita por cliente',
    'con_deuda': 'Clientes con deuda visitados',
    'deuda_vencida': 'Visitados con deuda vencida',
    'con_gestion': 'Visitas con pedido o cobro',
    'evaluacion': 'Visitas evaluadas',
    'sin_evaluacion': 'Visitas sin evaluar',
    'no_estaba': 'Clientes que no estaban',
    'fuera_rango': 'Visitas fuera de rango GPS',
  };

  static const _filtrosOrden = <({String clave, String etiqueta, bool alerta})>[
    (clave: 'todos', etiqueta: 'Últimos visitados', alerta: false),
    (clave: 'ultimos_clientes', etiqueta: '1 por cliente', alerta: false),
    (clave: 'con_deuda', etiqueta: 'Con deuda visitados', alerta: false),
    (clave: 'deuda_vencida', etiqueta: 'Deuda vencida', alerta: true),
    (clave: 'con_gestion', etiqueta: 'Con pedido o cobro', alerta: false),
    (clave: 'evaluacion', etiqueta: 'Evaluadas', alerta: false),
    (clave: 'sin_evaluacion', etiqueta: 'Sin evaluar', alerta: false),
    (clave: 'no_estaba', etiqueta: 'No estaba', alerta: false),
    (clave: 'fuera_rango', etiqueta: 'Fuera de GPS', alerta: false),
  ];

  static const _ordenes = <String, String>{
    'recientes': 'Recientes',
    'mayor_deuda': 'Mayor deuda',
    'mas_vencidos': 'Más vencidos',
    'mejor_eval': 'Mejor %',
    'menor_eval': 'Menor %',
  };

  final _scrollCtrl = ScrollController();
  final _buscVisCtrl = TextEditingController();
  final _buscRutCtrl = TextEditingController();
  Timer? _debVis;
  Timer? _debRut;

  _TabVisitas _tab = _TabVisitas.visitas;
  String _periodo = 'mes';
  String _desde = '';
  String _hasta = '';
  String _rol = 'todos';
  int _personaId = 0;
  int _personaUserId = 0;
  String _personaNombre = '';
  String _dia = '';
  String _filtro = 'todos';
  String _orden = 'recientes';
  String _q = '';
  int _pagina = 1;

  String _rutasSub = 'rutas';
  String _tipoRuta = 'todas';
  String _filtroCartera = 'deuda_sin_visita';
  String _qRuta = '';
  int _paginaCartera = 1;

  Map<String, dynamic> _config = {};
  Map<String, dynamic>? _datos;
  List<Map<String, dynamic>> _visitas = [];
  Map<String, dynamic>? _rutasData;
  List<Map<String, dynamic>> _cartera = [];

  bool _cargando = true;
  bool _cargandoMas = false;
  String? _error;
  int _reqSeq = 0;
  int _reqRutasSeq = 0;

  bool get _puedeGestionar => aBool(aMapa(_config['permisos'])['gestionar']);
  bool get _puedePlanificar => aBool(aMapa(_config['permisos'])['planificar']);
  bool get _puedeMiRuta => aBool(aMapa(_config['permisos'])['mi_ruta']);
  String get _hoy => txt(_config, 'hoy').isNotEmpty ? txt(_config, 'hoy') : DateTime.now().toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _debVis?.cancel();
    _debRut?.cancel();
    _scrollCtrl.dispose();
    _buscVisCtrl.dispose();
    _buscRutCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    final cache = await widget.api.leerCache('/mi-panel/visitas/inicio');
    if (cache != null && mounted && _datos == null) {
      _aplicarInicio(cache);
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/inicio', query: {'con_datos': '1', 'periodo': _periodo}));
      if (!mounted) return;
      _aplicarInicio(r);
      setState(() => _cargando = false);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (_datos == null) {
          _error = e.sinRed ? '${e.avisoCorto}. Desliza para reintentar.' : e.mensaje;
        }
      });
    }
  }

  void _aplicarInicio(Map<String, dynamic> r) {
    final cfg = aMapa(r['config']);
    final ini = aMapa(r['datos_iniciales']);
    setState(() {
      if (cfg.isNotEmpty) {
        _config = cfg;
        if (_desde.isEmpty) _desde = _hoy;
        if (_hasta.isEmpty) _hasta = _hoy;
      }
      if (ini.isNotEmpty) {
        _datos = ini;
        _visitas = (ini['visitas'] is List ? ini['visitas'] as List : const []).map((e) => aMapa(e)).toList();
      }
    });
  }

  Future<void> _cargarDatos({bool apendizar = false}) async {
    final seq = ++_reqSeq;
    setState(() {
      if (apendizar) {
        _cargandoMas = true;
      } else {
        _cargando = true;
        _error = null;
      }
    });
    final query = <String, String>{
      'periodo': _periodo,
      'pagina': '$_pagina',
    };
    if (_periodo == 'rango') {
      query['desde'] = _desde.isNotEmpty ? _desde : _hoy;
      query['hasta'] = _hasta.isNotEmpty ? _hasta : _hoy;
    }
    if (_rol != 'todos') query['rol'] = _rol;
    if (_personaId > 0) query['persona_id'] = '$_personaId';
    if (_dia.isNotEmpty) query['dia'] = _dia;
    if (_filtro != 'todos') query['filtro'] = _filtro;
    if (_orden != 'recientes') query['orden'] = _orden;
    if (_q.isNotEmpty) query['q'] = _q;

    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/datos', query: query));
      if (!mounted || seq != _reqSeq) return;
      final nuevas = (r['visitas'] is List ? r['visitas'] as List : const []).map((e) => aMapa(e)).toList();
      setState(() {
        _datos = r;
        _visitas = apendizar ? [..._visitas, ...nuevas] : nuevas;
        _cargando = false;
        _cargandoMas = false;
      });
    } on ApiError catch (e) {
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _cargando = false;
        _cargandoMas = false;
        if (_datos == null) _error = e.sinRed ? e.avisoCorto : e.mensaje;
      });
      if (_datos != null) {
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.sinRed ? e.avisoCorto : e.mensaje)));
      }
    }
  }

  Future<void> _cargarRutas({bool apendizarCartera = false}) async {
    final seq = ++_reqRutasSeq;
    setState(() {
      if (apendizarCartera) {
        _cargandoMas = true;
      } else {
        _cargando = true;
      }
    });
    final query = <String, String>{
      'filtro_cartera': _filtroCartera,
      'pagina': '$_paginaCartera',
    };
    if (_rol != 'todos') query['rol'] = _rol;
    if (_personaUserId > 0) query['user_id'] = '$_personaUserId';
    if (_tipoRuta != 'todas') query['tipo_ruta'] = _tipoRuta;
    if (_qRuta.isNotEmpty) query['q'] = _qRuta;

    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/rutas', query: query));
      if (!mounted || seq != _reqRutasSeq) return;
      final nuevaCart = (r['cartera'] is List ? r['cartera'] as List : const []).map((e) => aMapa(e)).toList();
      setState(() {
        _rutasData = r;
        _cartera = apendizarCartera ? [..._cartera, ...nuevaCart] : nuevaCart;
        _cargando = false;
        _cargandoMas = false;
      });
    } on ApiError catch (e) {
      if (!mounted || seq != _reqRutasSeq) return;
      setState(() {
        _cargando = false;
        _cargandoMas = false;
      });
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.sinRed ? e.avisoCorto : e.mensaje)));
    }
  }

  void _cambiarTab(_TabVisitas nuevo) {
    if (_tab == nuevo) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = nuevo);
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
    if (nuevo == _TabVisitas.rutas) {
      _cargarRutas();
    }
  }

  Future<void> _elegirFechaRango(bool esDesde) async {
    final base = DateTime.tryParse(esDesde ? _desde : _hasta) ?? DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (elegida == null || !mounted) return;
    final ymd = '${elegida.year}-${'${elegida.month}'.padLeft(2, '0')}-${'${elegida.day}'.padLeft(2, '0')}';
    setState(() {
      if (esDesde) {
        _desde = ymd;
      } else {
        _hasta = ymd;
      }
    });
  }

  Future<void> _abrirSelectorPersona() async {
    final eq = (_datos?['equipo'] is List ? _datos!['equipo'] as List : const []).map((e) => aMapa(e)).toList();
    final sel = await mostrarHojaSelectorPersona(context, equipo: eq, personaIdActual: _personaId);
    if (sel == null || !mounted) return;
    setState(() {
      _personaId = sel.sigehId;
      _personaUserId = sel.userId;
      _personaNombre = sel.nombre;
      _pagina = 1;
      _paginaCartera = 1;
    });
    if (_tab == _TabVisitas.rutas) {
      _cargarRutas();
    } else {
      _cargarDatos();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final titulo = switch (_tab) {
      _TabVisitas.visitas => 'Visitas',
      _TabVisitas.equipo => 'Equipo en calle',
      _TabVisitas.rutas => 'Rutas asignadas',
    };
    final perEtiq = _dia.isNotEmpty
        ? 'Día ${visFechaCorta(_dia)}'
        : (txt(aMapa(_datos?['periodo']), 'etiqueta').isNotEmpty ? txt(aMapa(_datos?['periodo']), 'etiqueta') : 'Mes');
    final alcance = txt(_config, 'alcance_etiqueta');
    final vencidosRutas = aInt(aMapa(_rutasData?['resumen_rutas'])['paradas_vencidas']);

    return Scaffold(
      backgroundColor: p.bg,
      body: Stack(
        children: [
          Column(
            children: [
              FcBarraCristal(
                bordeInferior: true,
                padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 6, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Semantics(
                          button: true,
                          label: 'Volver a Mi panel',
                          child: FcToque(
                            alTocar: () => Navigator.of(context).pop(),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: p.label),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                titulo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.label, letterSpacing: -0.3),
                              ),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      perEtiq,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                                    ),
                                  ),
                                  if (alcance.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                        decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                                        child: Text(
                                          alcance,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.label2),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FcToque(
                          alTocar: _abrirSelectorPersona,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 38, maxWidth: 132),
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                              color: _personaId > 0 ? p.tintSoft : p.fill,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _personaId > 0 && _personaNombre.isNotEmpty ? _personaNombre.split(' ').first : 'Equipo',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: _personaId > 0 ? p.tint : p.label,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: _personaId > 0 ? p.tint : p.label2),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_tab != _TabVisitas.rutas) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: FcControlSegmentado<String>(
                          valor: _periodo,
                          alto: 34,
                          tamanoLetra: 12.5,
                          opciones: const [
                            (valor: 'hoy', etiqueta: 'Hoy', badge: 0),
                            (valor: '7d', etiqueta: '7 días', badge: 0),
                            (valor: 'mes', etiqueta: 'Mes', badge: 0),
                            (valor: 'todo', etiqueta: 'Todo', badge: 0),
                            (valor: 'rango', etiqueta: 'Rango', badge: 0),
                          ],
                          alCambiar: (v) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _periodo = v;
                              _dia = '';
                              _pagina = 1;
                            });
                            if (v != 'rango') _cargarDatos();
                          },
                        ),
                      ),
                      if (_periodo == 'rango') ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: _BotonFechaRango(etiqueta: visFechaCorta(_desde.isEmpty ? _hoy : _desde), onTap: () => _elegirFechaRango(true), p: p),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _BotonFechaRango(etiqueta: visFechaCorta(_hasta.isEmpty ? _hoy : _hasta), onTap: () => _elegirFechaRango(false), p: p),
                              ),
                              const SizedBox(width: 6),
                              FcToque(
                                alTocar: () {
                                  setState(() {
                                    _dia = '';
                                    _pagina = 1;
                                  });
                                  _cargarDatos();
                                },
                                child: Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(11)),
                                  child: const Text('Ver', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    if (_cargando)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _tab == _TabVisitas.rutas ? _cargarRutas() : _cargarDatos(),
                  child: _error != null && _datos == null
                      ? ListView(
                          padding: const EdgeInsets.all(24),
                          children: [
                            const SizedBox(height: 48),
                            Icon(Icons.cloud_off_rounded, size: 42, color: p.label3),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: p.label2)),
                            const SizedBox(height: 16),
                            Center(
                              child: FcToque(
                                alTocar: _cargarInicio,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                                  decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(999)),
                                  child: const Text('Reintentar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView(
                          controller: _scrollCtrl,
                          padding: EdgeInsets.fromLTRB(14, 12, 14, MediaQuery.paddingOf(context).bottom + 98),
                          children: switch (_tab) {
                            _TabVisitas.visitas => _construirVistaVisitas(p),
                            _TabVisitas.equipo => _construirVistaEquipo(p),
                            _TabVisitas.rutas => _construirVistaRutas(p),
                          },
                        ),
                ),
              ),
            ],
          ),

          // Barra flotante inferior Liquid Glass + botón + Visitar
          Positioned(
            left: 12,
            right: 12,
            bottom: MediaQuery.paddingOf(context).bottom + 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: p.oscuro ? 0.42 : 0.14), blurRadius: 18, offset: const Offset(0, 8))],
                    ),
                    child: FcBarraCristal(
                      radio: 999,
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Expanded(
                            child: _ItemDock(
                              icono: Icons.location_on_outlined,
                              etiqueta: 'Visitas',
                              activo: _tab == _TabVisitas.visitas,
                              onTap: () => _cambiarTab(_TabVisitas.visitas),
                              p: p,
                            ),
                          ),
                          Expanded(
                            child: _ItemDock(
                              icono: Icons.group_outlined,
                              etiqueta: 'Equipo',
                              activo: _tab == _TabVisitas.equipo,
                              onTap: () => _cambiarTab(_TabVisitas.equipo),
                              p: p,
                            ),
                          ),
                          Expanded(
                            child: _ItemDock(
                              icono: Icons.alt_route_rounded,
                              etiqueta: 'Rutas',
                              activo: _tab == _TabVisitas.rutas,
                              badge: vencidosRutas,
                              onTap: () => _cambiarTab(_TabVisitas.rutas),
                              p: p,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_puedeGestionar) ...[
                  const SizedBox(width: 8),
                  FcToque(
                    alTocar: () async {
                      final ok = await mostrarHojaIniciarVisita(context, api: widget.api);
                      if (ok == true && mounted) {
                        _cargarDatos();
                      }
                    },
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      decoration: BoxDecoration(
                        color: p.tint,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [BoxShadow(color: p.tint.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, size: 19, color: Colors.white),
                          SizedBox(width: 3),
                          Text('Visitar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── VISTA 1: VISITAS ──

  List<Widget> _construirVistaVisitas(FcPaleta p) {
    final d = _datos;
    final cr = aMapa(d?['conteos_rol']);
    final res = aMapa(d?['resumen']);
    final cf = aMapa(d?['conteos_filtros']);
    final dias = (d?['tira_dias'] is List ? d!['tira_dias'] as List : const []).map((e) => aMapa(e)).toList();
    final eq = (d?['equipo'] is List ? d!['equipo'] as List : const []).map((e) => aMapa(e)).toList();
    final pag = aMapa(d?['paginacion']);

    return [
      _SelectorRol(
        rol: _rol,
        todos: d == null ? null : aInt(cr['todos']),
        vendedores: d == null ? null : aInt(cr['vendedor']),
        gerentes: d == null ? null : aInt(cr['gerente']),
        alCambiar: (v) {
          setState(() {
            _rol = v;
            _personaId = 0;
            _personaUserId = 0;
            _personaNombre = '';
            _dia = '';
            _pagina = 1;
          });
          _cargarDatos();
        },
      ),
      const SizedBox(height: 12),

      // Panel de lectura ejecutiva + tira de actividad por día
      FcGrupo(
        padding: const EdgeInsets.all(15),
        child: d == null
            ? _EsqueletoBloque(p: p)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (dias.length > 1) ...[
                    _TiraDiasActividad(
                      dias: dias,
                      diaActivo: _dia,
                      hoy: _hoy,
                      p: p,
                      alTocarDia: (f) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _dia = _dia == f ? '' : f;
                          _pagina = 1;
                        });
                        _cargarDatos();
                      },
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                    const SizedBox(height: 12),
                  ],
                  _LecturaEjecutiva(
                    res: res,
                    diaActivo: _dia,
                    p: p,
                    alFiltrarDeuda: () {
                      setState(() {
                        _filtro = 'con_deuda';
                        _orden = 'mayor_deuda';
                        _pagina = 1;
                      });
                      _cargarDatos();
                    },
                    alQuitarDia: () {
                      setState(() {
                        _dia = '';
                        _pagina = 1;
                      });
                      _cargarDatos();
                    },
                  ),
                ],
              ),
      ),

      // Tira horizontal de personas
      if (eq.length > 1) ...[
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Actividad por persona', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                  ),
                  if (_personaId > 0)
                    FcToque(
                      alTocar: () {
                        setState(() {
                          _personaId = 0;
                          _personaUserId = 0;
                          _personaNombre = '';
                          _pagina = 1;
                        });
                        _cargarDatos();
                      },
                      child: Text('Ver todos', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: eq.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final per = eq[i];
                    final pid = aInt(per['sigeh_id']);
                    final on = _personaId == pid;
                    final esGer = txt(per, 'rol_tipo') == 'gerente';
                    return FcToque(
                      alTocar: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (_personaId == pid) {
                            _personaId = 0;
                            _personaUserId = 0;
                            _personaNombre = '';
                          } else {
                            _personaId = pid;
                            _personaUserId = aInt(per['user_id']);
                            _personaNombre = txt(per, 'nombre');
                          }
                          _pagina = 1;
                        });
                        _cargarDatos();
                      },
                      child: SizedBox(
                        width: 62,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  padding: EdgeInsets.all(on ? 2 : 0),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: on ? Border.all(color: p.tint, width: 2) : null,
                                  ),
                                  child: Avatar(
                                    id: pid > 0 ? pid : aInt(per['user_id']),
                                    titulo: txt(per, 'nombre'),
                                    foto: txt(per, 'foto').isNotEmpty ? txt(per, 'foto') : null,
                                    usuarioId: aInt(per['user_id']),
                                    radio: 22,
                                    color: on ? p.tint : visRolColor(p, esGer),
                                  ),
                                ),
                                Positioned(
                                  right: -4,
                                  bottom: -2,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: p.label,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: p.card, width: 1.5),
                                    ),
                                    child: Text(
                                      '${aInt(per['visitas'])}',
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: p.bg, fontFeatures: fcTabular),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              txt(per, 'nombre').split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                                color: on ? p.tint : p.label2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],

      // Feed de visitas + buscador + orden + chips
      const SizedBox(height: 12),
      FcGrupo(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _filtroTitulos[_filtro] ?? 'Visitas',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${aInt(pag['total'])} ${aInt(pag['total']) == 1 ? 'visita' : 'visitas'}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _buscVisCtrl,
                    onChanged: (val) {
                      _debVis?.cancel();
                      _debVis = Timer(const Duration(milliseconds: 260), () {
                        setState(() {
                          _q = val.trim();
                          _pagina = 1;
                        });
                        _cargarDatos();
                      });
                    },
                    style: TextStyle(fontSize: 14, color: p.label),
                    decoration: InputDecoration(
                      hintText: 'Cliente, RIF, zona, vendedor...',
                      hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                      prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.label2),
                      suffixIcon: _buscVisCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.close_rounded, size: 18, color: p.label2),
                              onPressed: () {
                                _buscVisCtrl.clear();
                                setState(() {
                                  _q = '';
                                  _pagina = 1;
                                });
                                _cargarDatos();
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: p.card2,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  initialValue: _orden,
                  onSelected: (v) {
                    setState(() {
                      _orden = v;
                      _pagina = 1;
                    });
                    _cargarDatos();
                  },
                  itemBuilder: (_) => [
                    for (final e in _ordenes.entries)
                      PopupMenuItem<String>(value: e.key, child: Text(e.value)),
                  ],
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 92),
                          child: Text(
                            _ordenes[_orden] ?? 'Recientes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label),
                          ),
                        ),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: p.label2),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _filtrosOrden.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final flt = _filtrosOrden[i];
                  final on = _filtro == flt.clave;
                  final n = aInt(cf[flt.clave]);
                  return FcToque(
                    alTocar: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _filtro = flt.clave;
                        if ((flt.clave == 'con_deuda' || flt.clave == 'deuda_vencida') && _orden == 'recientes') {
                          _orden = flt.clave == 'deuda_vencida' ? 'mas_vencidos' : 'mayor_deuda';
                        } else if (flt.clave == 'todos' && (_orden == 'mayor_deuda' || _orden == 'mas_vencidos')) {
                          _orden = 'recientes';
                        }
                        _pagina = 1;
                      });
                      _cargarDatos();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? p.label : (flt.alerta && n > 0 ? p.redSoft : p.card2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            flt.etiqueta,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: on ? p.bg : (flt.alerta && n > 0 ? p.redInk : p.label2),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$n',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: on ? p.bg.withValues(alpha: 0.85) : (flt.alerta && n > 0 ? p.redInk : p.label),
                              fontFeatures: fcTabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            if (d == null)
              _EsqueletoBloque(p: p)
            else if (_visitas.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
                child: Column(
                  children: [
                    Icon(Icons.location_off_outlined, size: 32, color: p.label3),
                    const SizedBox(height: 8),
                    Text('Sin visitas con estos filtros', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                    const SizedBox(height: 4),
                    Text(
                      'Prueba cambiando el período, el rol o quitando algún filtro activo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, color: p.label2),
                    ),
                  ],
                ),
              )
            else ...[
              ..._construirListaVisitas(p),
              if (aBool(pag['hay_mas'])) ...[
                const SizedBox(height: 12),
                FcToque(
                  alTocar: _cargandoMas
                      ? null
                      : () {
                          _pagina += 1;
                          _cargarDatos(apendizar: true);
                        },
                  child: Container(
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(14)),
                    child: _cargandoMas
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text('Cargar más visitas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label)),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _construirListaVisitas(FcPaleta p) {
    final agrupar = _orden == 'recientes';
    if (!agrupar) {
      return [
        for (var i = 0; i < _visitas.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
          _FilaVisita(
            visita: _visitas[i],
            api: widget.api,
            p: p,
            onTap: () => _abrirDetalleVisita(aInt(_visitas[i]['id'])),
          ),
        ],
      ];
    }
    final grupos = <({String titulo, List<Map<String, dynamic>> items})>[];
    final mapa = <String, List<Map<String, dynamic>>>{};
    for (final v in _visitas) {
      final ymd = txt(v, 'fecha_ymd');
      if (!mapa.containsKey(ymd)) {
        final lista = <Map<String, dynamic>>[];
        mapa[ymd] = lista;
        grupos.add((titulo: txt(v, 'fecha_grupo'), items: lista));
      }
      mapa[ymd]!.add(v);
    }
    return [
      for (final g in grupos) ...[
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(g.titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.label2)),
              ),
              Text('${g.items.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label3, fontFeatures: fcTabular)),
            ],
          ),
        ),
        for (var i = 0; i < g.items.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
          _FilaVisita(
            visita: g.items[i],
            api: widget.api,
            p: p,
            onTap: () => _abrirDetalleVisita(aInt(g.items[i]['id'])),
          ),
        ],
      ],
    ];
  }

  Future<void> _abrirDetalleVisita(int id) async {
    final ok = await mostrarHojaDetalleVisita(
      context,
      api: widget.api,
      visitaId: id,
      puedeGestionar: _puedeGestionar,
    );
    if (ok == true && mounted) {
      _cargarDatos();
    }
  }

  // ── VISTA 2: EQUIPO (VENDEDORES VS GERENTES) ──

  List<Widget> _construirVistaEquipo(FcPaleta p) {
    final eq = (_datos?['equipo'] is List ? _datos!['equipo'] as List : const []).map((e) => aMapa(e)).toList();
    final gers = eq.where((x) => txt(x, 'rol_tipo') == 'gerente').toList();
    final vends = eq.where((x) => txt(x, 'rol_tipo') != 'gerente').toList();
    final maxV = eq.isEmpty ? 1 : (aInt(eq.first['visitas']) > 0 ? aInt(eq.first['visitas']) : 1);

    Widget bloque(String titulo, List<Map<String, dynamic>> lista, bool esGer) {
      final sumVis = lista.fold<int>(0, (acc, x) => acc + aInt(x['visitas']));
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FcGrupo(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label))),
                  Text('$sumVis visitas', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular)),
                ],
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < lista.length; i++) ...[
                if (i > 0) Divider(height: 18, color: p.sep.withValues(alpha: 0.35)),
                _FilaEquipo(
                  persona: lista[i],
                  esGerente: esGer,
                  ratio: (aInt(lista[i]['visitas']) / maxV).clamp(0.06, 1.0),
                  p: p,
                  alVerVisitas: () {
                    setState(() {
                      _personaId = aInt(lista[i]['sigeh_id']);
                      _personaUserId = aInt(lista[i]['user_id']);
                      _personaNombre = txt(lista[i], 'nombre');
                      _pagina = 1;
                      _tab = _TabVisitas.visitas;
                    });
                    _cargarDatos();
                  },
                  alVerRutas: aInt(lista[i]['user_id']) > 0
                      ? () {
                          setState(() {
                            _personaUserId = aInt(lista[i]['user_id']);
                            _personaNombre = txt(lista[i], 'nombre');
                            _paginaCartera = 1;
                            _tab = _TabVisitas.rutas;
                          });
                          _cargarRutas();
                        }
                      : null,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return [
      _SelectorRol(
        rol: _rol,
        alCambiar: (v) {
          setState(() {
            _rol = v;
            _personaId = 0;
            _personaUserId = 0;
            _personaNombre = '';
            _dia = '';
            _pagina = 1;
          });
          _cargarDatos();
        },
      ),
      const SizedBox(height: 12),
      if (eq.isEmpty)
        FcGrupo(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.group_off_outlined, size: 34, color: p.label3),
              const SizedBox(height: 8),
              Text('Sin actividad en este período', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
              const SizedBox(height: 4),
              Text('No hay visitas registradas por vendedores ni gerentes en el rango elegido.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: p.label2)),
            ],
          ),
        )
      else ...[
        if (gers.isNotEmpty) bloque('Gerentes', gers, true),
        if (vends.isNotEmpty) bloque('Vendedores', vends, false),
      ],
    ];
  }

  // ── VISTA 3: RUTAS ASIGNADAS Y CARTERA POR VISITAR ──

  List<Widget> _construirVistaRutas(FcPaleta p) {
    final rd = _rutasData;
    final rr = aMapa(rd?['resumen_rutas']);
    final rutas = (rd?['rutas'] is List ? rd!['rutas'] as List : const []).map((e) => aMapa(e)).toList();
    final cp = aMapa(rd?['cartera_paginacion']);

    return [
      FcGrupo(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Rutas y cobertura', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label))),
                if (_puedePlanificar)
                  FcToque(
                    alTocar: () => abrirPlanificarRutas(context, widget.api),
                    child: Text('Planificar ruta', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
                  )
                else if (_puedeMiRuta)
                  FcToque(
                    alTocar: () => abrirMisClientes(context, widget.api, conv: 0, pestana: 0),
                    child: Text('Mi ruta', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              rd == null
                  ? 'Cargando rutas asignadas y cartera...'
                  : '${aInt(rr['asignadas_activas'])} asignadas · ${aInt(rr['del_dia'])} del día'
                      '${aInt(rr['paradas_vencidas']) > 0 ? ' · ${aInt(rr['paradas_vencidas'])} paradas vencidas' : ''}'
                      ' · ${aInt(rr['deuda_sin_visita'])} con deuda sin visita (+15d)',
              style: TextStyle(fontSize: 13, color: p.label2, fontFeatures: fcTabular, height: 1.35),
            ),
            const SizedBox(height: 10),
            FcControlSegmentado<String>(
              valor: _rutasSub,
              alto: 36,
              opciones: const [
                (valor: 'rutas', etiqueta: 'Rutas asignadas', badge: 0),
                (valor: 'cartera', etiqueta: 'Cartera por visitar', badge: 0),
              ],
              alCambiar: (v) {
                HapticFeedback.selectionClick();
                setState(() => _rutasSub = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _buscRutCtrl,
              onChanged: (val) {
                _debRut?.cancel();
                _debRut = Timer(const Duration(milliseconds: 260), () {
                  setState(() {
                    _qRuta = val.trim();
                    _paginaCartera = 1;
                  });
                  _cargarRutas();
                });
              },
              style: TextStyle(fontSize: 14, color: p.label),
              decoration: InputDecoration(
                hintText: 'Buscar ruta, cliente, vendedor...',
                hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.label2),
                isDense: true,
                filled: true,
                fillColor: p.card2,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: _rutasSub == 'rutas'
                  ? ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final op in const [
                          (k: 'todas', l: 'Todas las rutas'),
                          (k: 'asignada', l: 'Asignadas (ciclo)'),
                          (k: 'propia', l: 'Del día'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _ChipSimple(
                              etiqueta: op.l,
                              activo: _tipoRuta == op.k,
                              p: p,
                              onTap: () {
                                setState(() => _tipoRuta = op.k);
                                _cargarRutas();
                              },
                            ),
                          ),
                      ],
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final op in const [
                          (k: 'deuda_sin_visita', l: 'Con deuda sin visita (+15d)', alerta: true),
                          (k: 'con_deuda', l: 'Todos con deuda', alerta: false),
                          (k: 'sin_visita_30d', l: 'Sin visita (+30d)', alerta: false),
                          (k: 'todos', l: 'Toda la cartera', alerta: false),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _ChipSimple(
                              etiqueta: op.l,
                              activo: _filtroCartera == op.k,
                              alerta: op.alerta,
                              p: p,
                              onTap: () {
                                setState(() {
                                  _filtroCartera = op.k;
                                  _paginaCartera = 1;
                                });
                                _cargarRutas();
                              },
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FcGrupo(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _rutasSub == 'rutas'
                        ? (_tipoRuta == 'asignada'
                            ? 'Rutas asignadas (ciclo)'
                            : (_tipoRuta == 'propia' ? 'Rutas del día' : 'Rutas asignadas y del día'))
                        : 'Cartera por visitar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _rutasSub == 'rutas'
                      ? '${rutas.length} ${rutas.length == 1 ? 'ruta' : 'rutas'}'
                      : '${aInt(cp['total'])} ${aInt(cp['total']) == 1 ? 'cliente' : 'clientes'}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (rd == null)
              _EsqueletoBloque(p: p)
            else if (_rutasSub == 'rutas')
              rutas.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Icon(Icons.alt_route_rounded, size: 32, color: p.label3),
                          const SizedBox(height: 8),
                          Text('Sin rutas en este filtro', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                          const SizedBox(height: 4),
                          Text('Revisa «Cartera por visitar» o planifica una nueva ruta.',
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: p.label2)),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < rutas.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          _TarjetaRuta(
                            ruta: rutas[i],
                            p: p,
                            onTap: () async {
                              final ok = await mostrarHojaDetalleRuta(
                                context,
                                api: widget.api,
                                ruta: rutas[i],
                                puedeGestionar: _puedeGestionar,
                              );
                              if (ok == true && mounted) _cargarRutas();
                            },
                          ),
                        ],
                      ],
                    )
            else ...[
              if (_cartera.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 32, color: p.greenInk),
                      const SizedBox(height: 8),
                      Text('Cartera al día', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                      const SizedBox(height: 4),
                      Text('No hay clientes pendientes con este filtro.', style: TextStyle(fontSize: 13.5, color: p.label2)),
                    ],
                  ),
                )
              else ...[
                for (var i = 0; i < _cartera.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                  _FilaCartera(
                    cliente: _cartera[i],
                    api: widget.api,
                    puedeGestionar: _puedeGestionar,
                    p: p,
                    alVisitarHecha: _cargarRutas,
                  ),
                ],
                if (aBool(cp['hay_mas'])) ...[
                  const SizedBox(height: 12),
                  FcToque(
                    alTocar: _cargandoMas
                        ? null
                        : () {
                            _paginaCartera += 1;
                            _cargarRutas(apendizarCartera: true);
                          },
                    child: Container(
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(14)),
                      child: _cargandoMas
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text('Cargar más clientes', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label)),
                    ),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    ];
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// COMPONENTES DE INTERFAZ DEL DASHBOARD
// ═══════════════════════════════════════════════════════════════════════════

class _SelectorRol extends StatelessWidget {
  const _SelectorRol({
    required this.rol,
    required this.alCambiar,
    this.todos,
    this.vendedores,
    this.gerentes,
  });

  final String rol;
  final ValueChanged<String> alCambiar;
  final int? todos;
  final int? vendedores;
  final int? gerentes;

  @override
  Widget build(BuildContext context) {
    return FcControlSegmentado<String>(
      valor: rol,
      alto: 38,
      tamanoLetra: 12.5,
      opciones: [
        (valor: 'todos', etiqueta: todos != null ? 'Todos ($todos)' : 'Todos', badge: 0),
        (valor: 'vendedor', etiqueta: vendedores != null ? 'Vendedores ($vendedores)' : 'Vendedores', badge: 0),
        (valor: 'gerente', etiqueta: gerentes != null ? 'Gerentes ($gerentes)' : 'Gerentes', badge: 0),
      ],
      alCambiar: alCambiar,
    );
  }
}

class _TiraDiasActividad extends StatelessWidget {
  const _TiraDiasActividad({
    required this.dias,
    required this.diaActivo,
    required this.hoy,
    required this.p,
    required this.alTocarDia,
  });

  final List<Map<String, dynamic>> dias;
  final String diaActivo;
  final String hoy;
  final FcPaleta p;
  final ValueChanged<String> alTocarDia;

  @override
  Widget build(BuildContext context) {
    var max = 1;
    for (final d in dias) {
      final t = aInt(d['total']);
      if (t > max) max = t;
    }
    final mesHoy = hoy.length >= 7 ? hoy.substring(0, 7) : '';

    final escala = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4);
    return SizedBox(
      height: (92 * escala).ceilToDouble(),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: dias.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final x = dias[i];
          final fecha = txt(x, 'fecha');
          final total = aInt(x['total']);
          final on = diaActivo == fecha;
          final esHoy = aBool(x['es_hoy']);
          final h = total > 0 ? (total / max * 38).clamp(7.0, 38.0) : 4.0;
          final otroMes = fecha.length >= 7 && mesHoy.isNotEmpty && fecha.substring(0, 7) != mesHoy && txt(x, 'mes_corto').isNotEmpty;
          final etiq = otroMes ? '${aInt(x['dia_num'])} ${txt(x, 'mes_corto')}' : '${txt(x, 'dia_sem')} ${aInt(x['dia_num'])}';

          return FcToque(
            alTocar: () => alTocarDia(fecha),
            child: Container(
              width: 50,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              decoration: BoxDecoration(
                color: on ? p.tintSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: on ? Border.all(color: p.tint.withValues(alpha: 0.45)) : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    total > 0 ? '$total' : '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on ? p.tint : p.label2, fontFeatures: fcTabular),
                  ),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: 14,
                        height: h,
                        decoration: BoxDecoration(
                          color: on ? p.tint : (total > 0 ? p.label.withValues(alpha: 0.78) : p.fill2),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    etiq,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: esHoy || on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? p.tint : (esHoy ? p.label : p.label3),
                      fontFeatures: fcTabular,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LecturaEjecutiva extends StatelessWidget {
  const _LecturaEjecutiva({
    required this.res,
    required this.diaActivo,
    required this.p,
    required this.alFiltrarDeuda,
    required this.alQuitarDia,
  });

  final Map<String, dynamic> res;
  final String diaActivo;
  final FcPaleta p;
  final VoidCallback alFiltrarDeuda;
  final VoidCallback alQuitarDia;

  @override
  Widget build(BuildContext context) {
    final tot = aInt(res['total_visitas']);
    final cliUn = aInt(res['clientes_unicos']);
    final vend = aInt(res['vendedores_visitas']);
    final ger = aInt(res['gerentes_visitas']);
    final conDeuda = aInt(res['clientes_con_deuda']);
    final deudaUsd = aNum(res['deuda_total_visitada_usd']);
    final venc = aInt(res['clientes_deuda_vencida']);
    final gest = aInt(res['con_gestion']);
    final pedUsd = aNum(res['pedidos_usd']);
    final cobUsd = aNum(res['cobros_usd']);
    final evalP = res['promedio_eval'] is num ? (res['promedio_eval'] as num).toInt() : null;
    final enSitio = aInt(res['en_sitio_gps']);
    final fuera = aInt(res['fuera_rango_gps']);

    final gestPartes = <String>[
      '$gest con pedido o cobro',
      if (pedUsd > 0) 'Pedidos ${visUsdCorto(pedUsd)}',
      if (cobUsd > 0) 'Cobros ${visUsdCorto(cobUsd)}',
      if (enSitio > 0 || fuera > 0) 'GPS $enSitio en sitio${fuera > 0 ? ' / $fuera fuera' : ''}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: '$tot ',
                      style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular, letterSpacing: -0.8),
                    ),
                    TextSpan(
                      text: '${tot == 1 ? 'visita' : 'visitas'} · $cliUn ${cliUn == 1 ? 'cliente' : 'clientes'}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                    ),
                  ],
                ),
              ),
            ),
            if (diaActivo.isNotEmpty)
              FcToque(
                alTocar: alQuitarDia,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8, top: 4),
                  child: Text('Ver período', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _PillChica('$vend vendedores', fondo: p.tintSoft, color: p.tint),
            _PillChica('$ger gerentes', fondo: visRolFondo(p, true), color: visRolColor(p, true)),
            if (evalP != null)
              _PillChica(
                '$evalP% prom.',
                fondo: evalP >= 70 ? p.greenSoft : (evalP >= 40 ? p.orangeSoft : p.redSoft),
                color: evalP >= 70 ? p.greenInk : (evalP >= 40 ? p.orangeInk : p.redInk),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                conDeuda > 0
                    ? '$conDeuda con deuda visitados · ${visUsd(deudaUsd)}${venc > 0 ? ' ($venc venc.)' : ''}'
                    : 'Sin clientes con deuda en este período',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
              ),
            ),
            if (conDeuda > 0)
              FcToque(
                alTocar: alFiltrarDeuda,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text('Filtrar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          gestPartes.join(' · '),
          style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular, height: 1.3),
        ),
      ],
    );
  }
}

class _FilaVisita extends StatelessWidget {
  const _FilaVisita({required this.visita, required this.api, required this.p, required this.onTap});

  final Map<String, dynamic> visita;
  final Api api;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final thumb = txt(visita, 'foto_thumb');
    final fotosN = aInt(visita['fotos_n']);
    final esGer = txt(visita, 'rol_tipo') == 'gerente';
    final conDeuda = aBool(visita['con_deuda']);
    final vencida = aBool(visita['deuda_vencida']);
    final enRango = visita['en_rango'] is bool ? visita['en_rango'] as bool : null;
    final distM = visita['distancia_m'] is num ? (visita['distancia_m'] as num).toInt() : null;
    final gestTags = (visita['gestion_tags'] is List ? visita['gestion_tags'] as List : const []).map((e) => aMapa(e)).toList();

    final tipo = txt(visita, 'tipo');
    final puntua = aBool(visita['puntua']);
    final pct = visita['porcentaje'] is num ? (visita['porcentaje'] as num).toInt() : null;

    Widget derBadge;
    if (tipo == 'no_estaba') {
      derBadge = _PillChica('Cerrado', fondo: p.redSoft, color: p.redInk);
    } else if (puntua && pct != null) {
      final bg = pct >= 70 ? p.greenSoft : (pct >= 40 ? p.orangeSoft : p.redSoft);
      final fg = pct >= 70 ? p.greenInk : (pct >= 40 ? p.orangeInk : p.redInk);
      derBadge = _PillChica('$pct%', fondo: bg, color: fg);
    } else {
      derBadge = _PillChica('Sin eval.', fondo: p.fill, color: p.label2);
    }

    return FcToque(
      alTocar: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(13)),
                  clipBehavior: Clip.antiAlias,
                  child: thumb.isNotEmpty
                      ? Image(
                          image: fcProveedorImagen(api, thumb),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Icon(Icons.storefront_outlined, size: 20, color: p.label3),
                        )
                      : Icon(Icons.storefront_outlined, size: 20, color: p.label3),
                ),
                if (fotosN > 1)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
                      child: Text('$fotosN', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: fcTabular)),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          txt(visita, 'cliente'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label, height: 1.25),
                        ),
                      ),
                      const SizedBox(width: 8),
                      derBadge,
                    ],
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _PillChica(txt(visita, 'rol_label'), fondo: visRolFondo(p, esGer), color: visRolColor(p, esGer)),
                      Text(
                        '${txt(visita, 'visitante')} · ${txt(visita, 'hora')}${txt(visita, 'zona').isNotEmpty ? ' · ${txt(visita, 'zona')}' : ''}',
                        style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                      ),
                    ],
                  ),
                  if (conDeuda || gestTags.isNotEmpty || enRango == false) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        if (conDeuda)
                          _PillChica(
                            'Debe ${visUsdCorto(aNum(visita['deuda_usd']))}${aInt(visita['dias_vencidos']) > 0 ? ' · ${aInt(visita['dias_vencidos'])}d venc.' : ''}',
                            fondo: vencida ? p.redSoft : p.orangeSoft,
                            color: vencida ? p.redInk : p.orangeInk,
                          ),
                        for (final tg in gestTags)
                          _PillChica(
                            txt(tg, 'texto'),
                            fondo: txt(tg, 'tipo') == 'cobro' ? p.greenSoft : p.tintSoft,
                            color: txt(tg, 'tipo') == 'cobro' ? p.greenInk : p.tint,
                          ),
                        if (enRango == false)
                          _PillChica(
                            distM != null
                                ? 'Fuera · ${distM >= 1000 ? '${(distM / 1000).toStringAsFixed(1)} km' : '$distM m'}'
                                : 'Fuera de GPS',
                            fondo: p.redSoft,
                            color: p.redInk,
                          ),
                      ],
                    ),
                  ],
                  if (txt(visita, 'observacion').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      txt(visita, 'observacion'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: p.label2, height: 1.3),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaEquipo extends StatelessWidget {
  const _FilaEquipo({
    required this.persona,
    required this.esGerente,
    required this.ratio,
    required this.p,
    required this.alVerVisitas,
    this.alVerRutas,
  });

  final Map<String, dynamic> persona;
  final bool esGerente;
  final double ratio;
  final FcPaleta p;
  final VoidCallback alVerVisitas;
  final VoidCallback? alVerRutas;

  @override
  Widget build(BuildContext context) {
    final cliUn = aInt(persona['clientes_unicos']);
    final conDeuda = aInt(persona['con_deuda']);
    final gest = aInt(persona['con_gestion']);
    final prom = persona['promedio_eval'] is num ? (persona['promedio_eval'] as num).toInt() : null;
    final stats = [
      '$cliUn ${cliUn == 1 ? 'cliente' : 'clientes'}',
      conDeuda > 0 ? '$conDeuda con deuda (${visUsdCorto(aNum(persona['deuda_usd']))})' : '0 con deuda',
      if (gest > 0) '$gest con pedido/cobro',
      if (prom != null) '$prom% eval.',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Avatar(
              id: aInt(persona['sigeh_id']) > 0 ? aInt(persona['sigeh_id']) : aInt(persona['user_id']),
              titulo: txt(persona, 'nombre'),
              foto: txt(persona, 'foto').isNotEmpty ? txt(persona, 'foto') : null,
              usuarioId: aInt(persona['user_id']),
              radio: 21,
              color: visRolColor(p, esGerente),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(persona, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
                  const SizedBox(height: 2),
                  Text(stats.join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${aInt(persona['visitas'])}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular)),
                Text(txt(persona, 'ultima_label'), style: TextStyle(fontSize: 11, color: p.label3)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            backgroundColor: p.fill,
            valueColor: AlwaysStoppedAnimation<Color>(visRolColor(p, esGerente)),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _BotonMiniEq(icono: Icons.location_on_outlined, etiqueta: 'Ver visitas', onTap: alVerVisitas, p: p),
            if (alVerRutas != null)
              _BotonMiniEq(icono: Icons.alt_route_rounded, etiqueta: 'Ver rutas y cartera', onTap: alVerRutas!, p: p),
          ],
        ),
      ],
    );
  }
}

class _TarjetaRuta extends StatelessWidget {
  const _TarjetaRuta({required this.ruta, required this.p, required this.onTap});

  final Map<String, dynamic> ruta;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final total = aInt(ruta['total_paradas']);
    final hechas = aInt(ruta['hechas']);
    final pct = total > 0 ? (hechas / total).clamp(0.0, 1.0) : 0.0;
    final esAsig = txt(ruta, 'origen') == 'asignada';
    final esGer = txt(ruta, 'rol_tipo') == 'gerente';

    return FcToque(
      alTocar: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.card2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.sep.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(ruta, 'nombre'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                      const SizedBox(height: 2),
                      Text(
                        '$hechas de $total paradas${txt(ruta, 'gerente').isNotEmpty ? ' · Asignó: ${txt(ruta, 'gerente')}' : ''}',
                        style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _PillChica(
                  esAsig ? 'Asignada · cada ${aInt(ruta['intervalo_dias'])}d' : 'Del día · ${txt(ruta, 'fecha_label')}',
                  fondo: esAsig ? p.tintSoft : p.fill,
                  color: esAsig ? p.tint : p.label2,
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 6,
                backgroundColor: p.fill,
                valueColor: AlwaysStoppedAnimation<Color>(p.green),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                _PillChica('${txt(ruta, 'rol_label')}: ${txt(ruta, 'vendedor')}', fondo: visRolFondo(p, esGer), color: visRolColor(p, esGer)),
                if (aInt(ruta['vencidas']) > 0)
                  _PillChica('${aInt(ruta['vencidas'])} vencidas', fondo: p.redSoft, color: p.redInk),
                if (aInt(ruta['tocan_hoy']) > 0)
                  _PillChica('${aInt(ruta['tocan_hoy'])} hoy/pronto', fondo: p.orangeSoft, color: p.orangeInk),
                if (aInt(ruta['con_deuda_n']) > 0)
                  _PillChica('${aInt(ruta['con_deuda_n'])} con deuda · ${visUsdCorto(aNum(ruta['deuda_ruta_usd']))}', fondo: p.orangeSoft, color: p.orangeInk),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaCartera extends StatelessWidget {
  const _FilaCartera({
    required this.cliente,
    required this.api,
    required this.puedeGestionar,
    required this.p,
    required this.alVisitarHecha,
  });

  final Map<String, dynamic> cliente;
  final Api api;
  final bool puedeGestionar;
  final FcPaleta p;
  final VoidCallback alVisitarHecha;

  @override
  Widget build(BuildContext context) {
    final esGer = txt(cliente, 'rol_tipo') == 'gerente';
    final deuda = aNum(cliente['deuda_usd']);
    final venc = aInt(cliente['dias_vencidos']);
    final uv = txt(cliente, 'ultima_visita');
    final uvTxt = uv.isNotEmpty ? 'Últ. visita $uv (hace ${aInt(cliente['dias_sin_visitar'])}d)' : 'Nunca visitado';
    final wa = txt(cliente, 'whatsapp_url');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(cliente, 'nombre'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _PillChica(txt(cliente, 'rol_label'), fondo: visRolFondo(p, esGer), color: visRolColor(p, esGer)),
                    Text(
                      '${txt(cliente, 'vendedor')}${txt(cliente, 'zona').isNotEmpty ? ' · ${txt(cliente, 'zona')}' : ''}',
                      style: TextStyle(fontSize: 12, color: p.label2),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    if (deuda > 0.01)
                      _PillChica(
                        'Debe ${visUsdCorto(deuda)}${venc > 0 ? ' · ${venc}d venc.' : ''}',
                        fondo: venc > 0 ? p.redSoft : p.orangeSoft,
                        color: venc > 0 ? p.redInk : p.orangeInk,
                      ),
                    _PillChica(uvTxt, fondo: p.fill, color: p.label2),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (wa.isNotEmpty)
                FcToque(
                  alTocar: () => abrirEnlace(context, wa),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                    child: Icon(Icons.chat_bubble_outline_rounded, size: 17, color: p.label),
                  ),
                ),
              if (puedeGestionar) ...[
                if (wa.isNotEmpty) const SizedBox(width: 6),
                FcToque(
                  alTocar: () async {
                    final ok = await abrirVisita(context, api, cliente: aInt(cliente['id']));
                    if (ok == true) alVisitarHecha();
                  },
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.label, borderRadius: BorderRadius.circular(999)),
                    child: Text('Visitar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.bg)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ItemDock extends StatelessWidget {
  const _ItemDock({
    required this.icono,
    required this.etiqueta,
    required this.activo,
    required this.onTap,
    required this.p,
    this.badge = 0,
  });

  final IconData icono;
  final String etiqueta;
  final bool activo;
  final VoidCallback onTap;
  final FcPaleta p;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: activo ? p.label : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, size: 17, color: activo ? p.bg : p.label2),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                etiqueta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: activo ? p.bg : p.label2),
              ),
            ),
            if (badge > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: p.orange, borderRadius: BorderRadius.circular(999)),
                child: Text('$badge', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: fcTabular)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PillChica extends StatelessWidget {
  const _PillChica(this.texto, {required this.fondo, required this.color});

  final String texto;
  final Color fondo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color, fontFeatures: fcTabular),
      ),
    );
  }
}

class _ChipSimple extends StatelessWidget {
  const _ChipSimple({required this.etiqueta, required this.activo, required this.p, required this.onTap, this.alerta = false});

  final String etiqueta;
  final bool activo;
  final FcPaleta p;
  final VoidCallback onTap;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? p.label : (alerta ? p.orangeSoft : p.card2),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          etiqueta,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: activo ? p.bg : (alerta ? p.orangeInk : p.label2),
          ),
        ),
      ),
    );
  }
}

class _BotonMiniEq extends StatelessWidget {
  const _BotonMiniEq({required this.icono, required this.etiqueta, required this.onTap, required this.p});

  final IconData icono;
  final String etiqueta;
  final VoidCallback onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 15, color: p.label),
            const SizedBox(width: 5),
            Text(etiqueta, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label)),
          ],
        ),
      ),
    );
  }
}

class _BotonFechaRango extends StatelessWidget {
  const _BotonFechaRango({required this.etiqueta, required this.onTap, required this.p});

  final String etiqueta;
  final VoidCallback onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(11), border: Border.all(color: p.sep.withValues(alpha: 0.4))),
        child: Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular)),
      ),
    );
  }
}

class _EsqueletoBloque extends StatelessWidget {
  const _EsqueletoBloque({required this.p});

  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(height: 32, width: 160, decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(10))),
        const SizedBox(height: 10),
        Container(height: 20, width: double.infinity, decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(10))),
        const SizedBox(height: 8),
        Container(height: 20, width: 220, decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(10))),
      ],
    );
  }
}
