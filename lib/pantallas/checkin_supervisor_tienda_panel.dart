import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/checkin_supervisor_ui.dart';
import 'checkin_supervisor_tienda.dart';
import 'visor_imagenes.dart';

enum _TabPanel { resumen, historial, preguntas }

class _PreguntaEditable {
  _PreguntaEditable({required this.clave, required String titulo, required this.tipo})
      : ctrl = TextEditingController(text: titulo);

  final String clave;
  final TextEditingController ctrl;
  String tipo;

  void dispose() => ctrl.dispose();
}

/// Dashboard nativo en Mi Panel para «Supervisión Master» (Checkin de Supervisor de Tienda),
/// diseñado con estética Apple iOS (HIG + Liquid Glass).
class CheckinSupervisorTiendaPanelPantalla extends StatefulWidget {
  const CheckinSupervisorTiendaPanelPantalla({
    super.key,
    required this.api,
    this.verInicial = 0,
    this.tabInicial = 'resumen',
  });

  final Api api;
  final int verInicial;
  final String tabInicial;

  @override
  State<CheckinSupervisorTiendaPanelPantalla> createState() => _CheckinSupervisorTiendaPanelPantallaState();
}

class _CheckinSupervisorTiendaPanelPantallaState extends State<CheckinSupervisorTiendaPanelPantalla> {
  final _scroll = ScrollController();
  final _histBuscarCtrl = TextEditingController();
  Timer? _debounceBuscar;

  bool _tituloCompacto = false;
  bool _cargandoInicio = true;
  String? _errorInicio;

  bool _puedeCrear = false;
  bool _puedeEditarPlantilla = false;
  bool _puedeEliminar = false;

  _TabPanel _tab = _TabPanel.resumen;
  int _verId = 0;

  // Filtros compartidos
  String _periodo = 'mes';
  int _locationId = 0;

  // Resumen
  bool _cargandoResumen = false;
  String? _errorResumen;
  Map<String, dynamic>? _resumen;

  // Historial
  bool _cargandoHistorial = false;
  bool _cargandoMas = false;
  String? _errorHistorial;
  String _resultadoFiltro = '';
  String _qHistorial = '';
  int _paginaHistorial = 1;
  bool _hayMasHistorial = false;
  List<Map<String, dynamic>> _filasHistorial = const [];

  // Detalle
  bool _cargandoDetalle = false;
  bool _eliminandoDetalle = false;
  String? _errorDetalle;
  Map<String, dynamic>? _visitaDetalle;

  // Preguntas
  bool _cargandoPreguntas = false;
  bool _guardandoPreguntas = false;
  String? _errorPreguntas;
  ({bool ok, String msg})? _avisoPreguntas;
  final List<_PreguntaEditable> _preguntas = [];

  @override
  void initState() {
    super.initState();
    _tab = switch (widget.tabInicial) {
      'historial' => _TabPanel.historial,
      'preguntas' => _TabPanel.preguntas,
      _ => _TabPanel.resumen,
    };
    _verId = widget.verInicial;
    _scroll.addListener(_alDesplazar);
    _cargarInicio();
  }

  @override
  void dispose() {
    _debounceBuscar?.cancel();
    _scroll.removeListener(_alDesplazar);
    _scroll.dispose();
    _histBuscarCtrl.dispose();
    _liberarPreguntas();
    super.dispose();
  }

  void _liberarPreguntas() {
    for (final p in _preguntas) {
      p.dispose();
    }
    _preguntas.clear();
  }

  void _alDesplazar() {
    final mostrar = _verId > 0 || (_scroll.hasClients && _scroll.offset > 34);
    if (mostrar != _tituloCompacto && mounted) {
      setState(() => _tituloCompacto = mostrar);
    }
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargandoInicio = true;
      _errorInicio = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/checkin-supervisor-tienda/inicio'));
      if (!mounted) return;
      setState(() {
        _puedeCrear = aBool(r['puede_crear']);
        _puedeEditarPlantilla = aBool(r['puede_editar_plantilla']);
        _puedeEliminar = aBool(r['puede_eliminar']);
        _cargandoInicio = false;
      });
      if (_verId > 0) {
        await _abrirDetalle(_verId);
      } else {
        await _cargarTabActual();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoInicio = false;
        _errorInicio = e.toString();
      });
    }
  }

  Future<void> _cargarTabActual() {
    return switch (_tab) {
      _TabPanel.resumen => _cargarResumen(),
      _TabPanel.historial => _cargarHistorial(anexar: false),
      _TabPanel.preguntas => _cargarPreguntas(),
    };
  }

  Future<void> _cargarResumen() async {
    setState(() {
      _cargandoResumen = true;
      _errorResumen = null;
    });
    try {
      final r = exigirExito(await widget.api.get(
        '/mi-panel/checkin-supervisor-tienda/resumen',
        query: {'periodo': _periodo, 'location_id': '$_locationId'},
      ));
      if (!mounted) return;
      setState(() {
        _resumen = aMapa(r['datos']);
        _cargandoResumen = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoResumen = false;
        _errorResumen = e.toString();
      });
    }
  }

  Future<void> _cargarHistorial({required bool anexar}) async {
    if (anexar) {
      if (_cargandoMas) return;
      setState(() => _cargandoMas = true);
    } else {
      _paginaHistorial = 1;
      setState(() {
        _cargandoHistorial = true;
        _errorHistorial = null;
      });
    }
    try {
      final r = exigirExito(await widget.api.get(
        '/mi-panel/checkin-supervisor-tienda/historial',
        query: {
          'periodo': _periodo,
          'location_id': '$_locationId',
          'resultado': _resultadoFiltro,
          'q': _qHistorial,
          'pagina': '$_paginaHistorial',
        },
      ));
      if (!mounted) return;
      final d = aMapa(r['datos']);
      final nuevas = aListaDeMapas(d['filas']);
      setState(() {
        _filasHistorial = anexar ? [..._filasHistorial, ...nuevas] : nuevas;
        _hayMasHistorial = aBool(d['hay_mas']);
        _cargandoHistorial = false;
        _cargandoMas = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoHistorial = false;
        _cargandoMas = false;
        _errorHistorial = e.toString();
      });
    }
  }

  Future<void> _abrirDetalle(int id) async {
    setState(() {
      _verId = id;
      _tituloCompacto = true;
      _cargandoDetalle = true;
      _errorDetalle = null;
      _visitaDetalle = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/checkin-supervisor-tienda/visita/$id'));
      if (!mounted) return;
      setState(() {
        _visitaDetalle = aMapa(r['visita']);
        _cargandoDetalle = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoDetalle = false;
        _errorDetalle = e.toString();
      });
    }
  }

  Future<void> _eliminarVisitaActual() async {
    final v = _visitaDetalle;
    if (v == null || _eliminandoDetalle) return;
    final codigo = aTexto(v['codigo']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Eliminar check-in'),
        content: Text('¿Eliminar permanentemente $codigo? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _eliminandoDetalle = true);
    try {
      exigirExito(await widget.api.delete('/mi-panel/checkin-supervisor-tienda/visita/${aInt(v['id'])}'));
      if (!mounted) return;
      setState(() {
        _eliminandoDetalle = false;
        _verId = 0;
        _visitaDetalle = null;
        _tituloCompacto = false;
      });
      await _cargarTabActual();
    } catch (e) {
      if (!mounted) return;
      setState(() => _eliminandoDetalle = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _cargarPreguntas() async {
    setState(() {
      _cargandoPreguntas = true;
      _errorPreguntas = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/checkin-supervisor-tienda/plantilla'));
      if (!mounted) return;
      final lista = aListaDeMapas(r['preguntas']);
      if (r.containsKey('puede_editar')) {
        _puedeEditarPlantilla = aBool(r['puede_editar']);
      }
      _liberarPreguntas();
      for (final item in lista) {
        _preguntas.add(_PreguntaEditable(
          clave: aTexto(item['clave']),
          titulo: aTexto(item['titulo']),
          tipo: aTexto(item['tipo']) == 'observacion' ? 'observacion' : 'evaluacion',
        ));
      }
      setState(() => _cargandoPreguntas = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoPreguntas = false;
        _errorPreguntas = e.toString();
      });
    }
  }

  Future<void> _guardarPreguntas() async {
    if (_guardandoPreguntas) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _guardandoPreguntas = true;
      _avisoPreguntas = null;
    });
    try {
      final payload = [
        for (final item in _preguntas)
          {
            'clave': item.clave,
            'titulo': item.ctrl.text.trim(),
            'tipo': item.tipo,
          },
      ];
      final r = exigirExito(await widget.api.postJson(
        '/mi-panel/checkin-supervisor-tienda/plantilla',
        {'preguntas': payload},
      ));
      if (!mounted) return;
      final nuevas = aListaDeMapas(r['preguntas']);
      _liberarPreguntas();
      for (final item in nuevas) {
        _preguntas.add(_PreguntaEditable(
          clave: aTexto(item['clave']),
          titulo: aTexto(item['titulo']),
          tipo: aTexto(item['tipo']) == 'observacion' ? 'observacion' : 'evaluacion',
        ));
      }
      HapticFeedback.lightImpact();
      setState(() {
        _guardandoPreguntas = false;
        _avisoPreguntas = (ok: true, msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Preguntas actualizadas.');
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardandoPreguntas = false;
        _avisoPreguntas = (ok: false, msg: e.toString());
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  Future<void> _restaurarPreguntas() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Restaurar plantilla'),
        content: const Text('¿Restaurar las 18 preguntas originales de Supervisión Master?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Restaurar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _guardandoPreguntas = true;
      _avisoPreguntas = null;
    });
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/checkin-supervisor-tienda/plantilla/restaurar'));
      if (!mounted) return;
      final nuevas = aListaDeMapas(r['preguntas']);
      _liberarPreguntas();
      for (final item in nuevas) {
        _preguntas.add(_PreguntaEditable(
          clave: aTexto(item['clave']),
          titulo: aTexto(item['titulo']),
          tipo: aTexto(item['tipo']) == 'observacion' ? 'observacion' : 'evaluacion',
        ));
      }
      setState(() {
        _guardandoPreguntas = false;
        _avisoPreguntas = (ok: true, msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Plantilla restaurada.');
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardandoPreguntas = false;
        _avisoPreguntas = (ok: false, msg: e.toString());
      });
    }
  }

  Future<void> _nuevoCheckin({int locationInicial = 0}) async {
    final res = await abrirCheckinSupervisorTienda(
      context,
      api: widget.api,
      locationInicial: locationInicial,
    );
    if (!mounted) return;
    if (res != null) {
      await _cargarTabActual();
    }
  }

  void _volver() {
    if (_verId > 0) {
      setState(() {
        _verId = 0;
        _visitaDetalle = null;
        _errorDetalle = null;
        _tituloCompacto = false;
      });
      _cargarTabActual();
      return;
    }
    Navigator.of(context).pop();
  }

  void _cambiarTab(_TabPanel nuevo) {
    if (_tab == nuevo && _verId == 0) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = nuevo;
      _verId = 0;
      _avisoPreguntas = null;
      _tituloCompacto = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _cargarTabActual();
  }

  Future<void> _elegirTiendaFiltro(List<Map<String, dynamic>> tiendas) async {
    final elegida = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: SupPaleta.of(context).bg,
      builder: (hoja) {
        final p = SupPaleta.of(hoja);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.7),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text('Filtrar por tienda', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.label)),
                ),
                SupInsetGroup(
                  children: [
                    ListTile(
                      title: Text('Todas las tiendas (${tiendas.length})', style: TextStyle(fontWeight: FontWeight.w600, color: p.label)),
                      trailing: _locationId == 0 ? Icon(Icons.check_rounded, color: p.tint) : null,
                      onTap: () => Navigator.of(hoja).pop(0),
                    ),
                    for (final t in tiendas) ...[
                      const SupSeparador(),
                      ListTile(
                        title: Text(aTexto(t['nombre']), style: TextStyle(fontWeight: FontWeight.w500, color: p.label)),
                        trailing: _locationId == aInt(t['id']) ? Icon(Icons.check_rounded, color: p.tint) : null,
                        onTap: () => Navigator.of(hoja).pop(aInt(t['id'])),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (elegida != null && elegida != _locationId && mounted) {
      setState(() => _locationId = elegida);
      _cargarResumen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final navTitulo = _verId > 0
        ? (aTexto(_visitaDetalle?['codigo']).isNotEmpty ? aTexto(_visitaDetalle?['codigo']) : 'Detalle')
        : switch (_tab) {
            _TabPanel.resumen => 'Supervisión Master',
            _TabPanel.historial => 'Historial',
            _TabPanel.preguntas => 'Preguntas',
          };

    final mostrarTabs = !_cargandoInicio && _errorInicio == null && _verId == 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _volver();
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: Stack(
          children: [
            Column(
              children: [
                SupGlassNavBar(
                  titulo: navTitulo,
                  mostrarTitulo: _verId > 0 || _tituloCompacto,
                  textoAtras: _verId > 0 ? 'Atrás' : 'Panel',
                  alVolver: _volver,
                  derecha: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BotonObservacionCheckin(
                        api: widget.api,
                        soloIcono: true,
                      ),
                      if (_puedeCrear && _verId == 0 && !_cargandoInicio) ...[
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: 'Nuevo check-in',
                          child: GestureDetector(
                            key: const ValueKey('sup_panel_btn_nuevo'),
                            onTap: _nuevoCheckin,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: p.tint,
                                shape: BoxShape.circle,
                                boxShadow: [BoxShadow(color: p.tint.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 2))],
                              ),
                              child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: _cargandoInicio
                      ? Center(child: CircularProgressIndicator(color: p.tint))
                      : _errorInicio != null
                          ? _cajaError(p, _errorInicio!, _cargarInicio)
                          : RefreshIndicator(
                              color: p.tint,
                              onRefresh: () => _verId > 0 ? _abrirDetalle(_verId) : _cargarTabActual(),
                              child: SingleChildScrollView(
                                controller: _scroll,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(16, 10, 16, mostrarTabs ? 114 : 32),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 720),
                                    child: _verId > 0
                                        ? _vistaDetalle(p)
                                        : switch (_tab) {
                                            _TabPanel.resumen => _vistaResumen(p),
                                            _TabPanel.historial => _vistaHistorial(p),
                                            _TabPanel.preguntas => _vistaPreguntas(p),
                                          },
                                  ),
                                ),
                              ),
                            ),
                ),
              ],
            ),
            if (mostrarTabs)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _barraTabsFlotante(p),
              ),
          ],
        ),
      ),
    );
  }

  Widget _barraTabsFlotante(SupPaleta p) {
    Widget boton(_TabPanel tab, IconData icono, String texto, String keyId) {
      final activo = _tab == tab;
      return Expanded(
        child: GestureDetector(
          key: ValueKey(keyId),
          behavior: HitTestBehavior.opaque,
          onTap: () => _cambiarTab(tab),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            decoration: BoxDecoration(
              color: activo ? p.tintSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icono, size: 22, color: activo ? p.tint : p.label2),
                const SizedBox(height: 2),
                Text(
                  texto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                    color: activo ? p.tint : p.label2,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SupGlassDock(
          radio: 999,
          padding: const EdgeInsets.all(5),
          margen: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(
            children: [
              boton(_TabPanel.resumen, Icons.pie_chart_rounded, 'Resumen', 'sup_tab_resumen'),
              boton(_TabPanel.historial, Icons.history_rounded, 'Historial', 'sup_tab_historial'),
              boton(_TabPanel.preguntas, Icons.checklist_rounded, 'Preguntas', 'sup_tab_preguntas'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tituloGrande(SupPaleta p, String texto) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
      child: Text(
        texto,
        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.7, color: p.label),
      ),
    );
  }

  Widget _cajaError(SupPaleta p, String msg, VoidCallback alReintentar) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: SupInsetGroup(
        padding: const EdgeInsets.all(20),
        children: [
          Text(msg, textAlign: TextAlign.center, style: TextStyle(color: p.redInk, fontSize: 14.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: alReintentar,
            style: FilledButton.styleFrom(backgroundColor: p.tint),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }

  Widget _vistaResumen(SupPaleta p) {
    final d = _resumen;
    final tiendas = aListaDeMapas(d?['tiendas']);
    final nombreTiendaSel = _locationId == 0
        ? 'Todas las tiendas (${tiendas.length})'
        : aTexto(tiendas.where((t) => aInt(t['id']) == _locationId).firstOrNull?['nombre']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tituloGrande(p, 'Supervisión Master'),
        SupSegmentedControl<String>(
          valor: _periodo,
          opciones: const [
            (valor: 'hoy', etiqueta: 'Hoy'),
            (valor: 'semana', etiqueta: 'Semana'),
            (valor: 'mes', etiqueta: 'Mes'),
            (valor: 'todo', etiqueta: 'Todo'),
          ],
          alCambiar: (v) {
            setState(() => _periodo = v);
            _cargarResumen();
          },
        ),
        const SizedBox(height: 10),
        if (tiendas.isNotEmpty)
          Material(
            color: p.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('sup_filtro_tienda'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => _elegirTiendaFiltro(tiendas),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Icon(Icons.storefront_rounded, size: 18, color: p.tint),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        nombreTiendaSel.isEmpty ? 'Todas las tiendas' : nombreTiendaSel,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.label),
                      ),
                    ),
                    Icon(Icons.unfold_more_rounded, size: 20, color: p.label2),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (_cargandoResumen && d == null)
          SupInsetGroup(
            padding: const EdgeInsets.all(28),
            children: [Center(child: CircularProgressIndicator(color: p.tint))],
          )
        else if (_errorResumen != null && d == null)
          _cajaError(p, _errorResumen!, _cargarResumen)
        else if (d != null)
          ..._contenidoResumen(p, d),
      ],
    );
  }

  List<Widget> _contenidoResumen(SupPaleta p, Map<String, dynamic> d) {
    final k = aMapa(d['kpis']);
    final visitas = aInt(k['visitas']);
    final promedio = aNum(k['promedio']);
    final aprobados = aInt(k['aprobados']);
    final criticos = aInt(k['criticos']);
    final visitadas = aInt(k['tiendas_visitadas']);
    final totalTiendas = aInt(k['tiendas_total']);
    final noCumple = aInt(k['no_cumple']);
    final regular = aInt(k['regular']);
    final ringColor = visitas > 0 ? supColorPuntaje(p, promedio) : p.gray;

    final faltantes = aListaDeMapas(d['faltantes']);
    final porTienda = aListaDeMapas(d['por_tienda']);
    final incidencias = aListaDeMapas(d['incidencias']);

    Widget metrica(String titulo, String valor, String sub, {Color? colorValor}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2)),
            Text(
              valor,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: colorValor ?? p.label,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.label2)),
          ],
        );

    return [
      SupInsetGroup(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              SupAnilloPorcentaje(
                porcentaje: visitas > 0 ? promedio : 0,
                color: ringColor,
                centro: visitas > 0 ? '${promedio.round()}%' : '—',
                subtitulo: 'Promedio',
                tamano: 108,
                grosor: 11,
                tamanoCentro: 23,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: metrica('Visitas', '$visitas', '$aprobados ok · $criticos crít.')),
                        const SizedBox(width: 8),
                        Expanded(child: metrica('Cobertura', '$visitadas/$totalTiendas', '${(totalTiendas - visitadas).clamp(0, 9999)} pendientes')),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: metrica('No cumple', '$noCumple', 'Regular: $regular', colorValor: noCumple > 0 ? p.redInk : p.greenInk)),
                        const SizedBox(width: 8),
                        Expanded(child: metrica('Meta', '85%', '≥ 85% aprobado')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      if (faltantes.isNotEmpty && _locationId == 0) ...[
        SupSectionHeader('Pendientes por supervisar', derecha: '${faltantes.length}'),
        SizedBox(
          height: 108,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: faltantes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final f = faltantes[i];
              final fid = aInt(f['id']);
              return SizedBox(
                width: 168,
                child: Material(
                  color: p.card,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    key: ValueKey('sup_pend_$fid'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: _puedeCrear ? () => _nuevoCheckin(locationInicial: fid) : null,
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              aTexto(f['nombre']),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.25, color: p.label),
                            ),
                          ),
                          if (_puedeCrear)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Evaluar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.tint)),
                                Icon(Icons.chevron_right_rounded, size: 16, color: p.tint),
                              ],
                            )
                          else
                            Text('Sin visita', style: TextStyle(fontSize: 12.5, color: p.label2)),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
      SupSectionHeader('Desempeño por tienda', derecha: '${porTienda.length}'),
      if (porTienda.isEmpty)
        SupInsetGroup(
          padding: const EdgeInsets.all(20),
          children: [Text('Sin tiendas disponibles.', textAlign: TextAlign.center, style: TextStyle(color: p.label2))],
        )
      else
        SupInsetGroup(
          children: [
            for (var i = 0; i < porTienda.length; i++) ...[
              if (i > 0) const SupSeparador(),
              _filaDesempenoTienda(p, porTienda[i]),
            ],
          ],
        ),
      if (incidencias.isNotEmpty) ...[
        const SupSectionHeader('Puntos con más incidencias', derecha: 'Top'),
        SupInsetGroup(
          children: [
            for (var i = 0; i < incidencias.length; i++) ...[
              if (i > 0) const SupSeparador(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(aTexto(incidencias[i]['titulo']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.label)),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 5,
                      children: [
                        if (aInt(incidencias[i]['no_cumple']) > 0)
                          SupPastilla(texto: '${aInt(incidencias[i]['no_cumple'])} mal', clave: 'no_cumple'),
                        if (aInt(incidencias[i]['regular']) > 0)
                          SupPastilla(texto: '${aInt(incidencias[i]['regular'])} reg.', clave: 'regular'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    ];
  }

  Widget _filaDesempenoTienda(SupPaleta p, Map<String, dynamic> t) {
    final visitas = aInt(t['visitas']);
    final tiene = visitas > 0;
    final prom = aNum(t['promedio']);
    final resultado = aTexto(t['resultado']);
    final ultimaId = aInt(t['ultima_id']);
    final noCumple = aInt(t['no_cumple']);
    final ultimaFecha = aTexto(t['ultima_fecha']);
    final col = tiene ? supColorPuntaje(p, prom) : p.gray;

    final cuerpo = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(aTexto(t['nombre']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: p.label)),
                    ),
                    const SizedBox(width: 8),
                    SupPastilla(
                      texto: tiene ? supPctTxt(prom) : 'Pendiente',
                      clave: tiene ? (resultado.isEmpty ? 'aprobado' : resultado) : 'pend',
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$visitas ${visitas == 1 ? 'visita' : 'visitas'}${noCumple > 0 ? ' · $noCumple no cumple' : ''}',
                        style: TextStyle(fontSize: 12.5, color: p.label2),
                      ),
                    ),
                    Text(ultimaFecha.isEmpty ? 'Sin visitas' : ultimaFecha, style: TextStyle(fontSize: 12, color: p.label2)),
                  ],
                ),
                if (tiene) ...[
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (prom / 100.0).clamp(0.04, 1.0),
                      minHeight: 5,
                      backgroundColor: p.fill,
                      valueColor: AlwaysStoppedAnimation(col),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (ultimaId > 0) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: p.label3, size: 22),
          ],
        ],
      ),
    );

    if (ultimaId <= 0) return cuerpo;
    return InkWell(
      key: ValueKey('sup_tienda_ver_$ultimaId'),
      onTap: () => _abrirDetalle(ultimaId),
      child: cuerpo,
    );
  }

  Widget _vistaHistorial(SupPaleta p) {
    const filtros = [
      ('', 'Todas'),
      ('aprobado', 'Aprobado'),
      ('atencion', 'Atención'),
      ('critico', 'Crítico'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tituloGrande(p, 'Historial'),
        SupSearchField(
          campoKey: const ValueKey('sup_hist_buscar'),
          controlador: _histBuscarCtrl,
          placeholder: 'Tienda, supervisor o código',
          alCambiar: (v) {
            _qHistorial = v;
            _debounceBuscar?.cancel();
            _debounceBuscar = Timer(const Duration(milliseconds: 300), () {
              if (mounted) _cargarHistorial(anexar: false);
            });
          },
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in filtros) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('sup_hist_filtro_${f.$1.isEmpty ? 'todas' : f.$1}'),
                    label: Text(f.$2),
                    selected: _resultadoFiltro == f.$1,
                    selectedColor: p.tintSoft,
                    backgroundColor: p.fill,
                    side: BorderSide(color: _resultadoFiltro == f.$1 ? p.tint : Colors.transparent),
                    labelStyle: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _resultadoFiltro == f.$1 ? p.tint : p.label,
                    ),
                    onSelected: (_) {
                      setState(() => _resultadoFiltro = f.$1);
                      _cargarHistorial(anexar: false);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_cargandoHistorial && _filasHistorial.isEmpty)
          SupInsetGroup(
            padding: const EdgeInsets.all(28),
            children: [Center(child: CircularProgressIndicator(color: p.tint))],
          )
        else if (_errorHistorial != null && _filasHistorial.isEmpty)
          _cajaError(p, _errorHistorial!, () => _cargarHistorial(anexar: false))
        else if (_filasHistorial.isEmpty)
          SupInsetGroup(
            padding: const EdgeInsets.all(28),
            children: [Text('No hay check-ins con estos filtros.', textAlign: TextAlign.center, style: TextStyle(color: p.label2, fontSize: 15))],
          )
        else ...[
          SupInsetGroup(
            children: [
              for (var i = 0; i < _filasHistorial.length; i++) ...[
                if (i > 0) const SupSeparador(),
                _filaHistorial(p, _filasHistorial[i]),
              ],
            ],
          ),
          if (_hayMasHistorial) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _cargandoMas
                  ? null
                  : () {
                      _paginaHistorial++;
                      _cargarHistorial(anexar: true);
                    },
              style: FilledButton.styleFrom(
                backgroundColor: p.card,
                foregroundColor: p.tint,
                minimumSize: const Size(double.infinity, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(_cargandoMas ? 'Cargando…' : 'Cargar más', style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ],
      ],
    );
  }

  Widget _filaHistorial(SupPaleta p, Map<String, dynamic> f) {
    final id = aInt(f['id']);
    final pct = aNum(f['porcentaje']);
    final res = aTexto(f['resultado']);
    return InkWell(
      key: ValueKey('sup_visita_$id'),
      onTap: () => _abrirDetalle(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(aTexto(f['location_nombre']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: p.label)),
                      ),
                      const SizedBox(width: 8),
                      SupPastilla(texto: supPctTxt(pct), clave: res),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text('${aTexto(f['codigo'])} · ${aTexto(f['supervisor_nombre'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.label2)),
                      ),
                      const SizedBox(width: 6),
                      Text(aTexto(f['fecha']), style: TextStyle(fontSize: 12, color: p.label2)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${aInt(f['cumple'])} cumple · ${aInt(f['regular'])} reg. · ${aInt(f['no_cumple'])} no cumple',
                          style: TextStyle(fontSize: 12, color: p.label2),
                        ),
                      ),
                      if (aBool(f['tiene_requerimientos']))
                        Text('Con requerimientos', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.tint)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: p.label3, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _vistaDetalle(SupPaleta p) {
    if (_cargandoDetalle) {
      return SupInsetGroup(
        padding: const EdgeInsets.all(28),
        children: [Center(child: CircularProgressIndicator(color: p.tint))],
      );
    }
    if (_errorDetalle != null || _visitaDetalle == null) {
      return _cajaError(p, _errorDetalle ?? 'No se encontró este check-in.', () => _abrirDetalle(_verId));
    }
    final v = _visitaDetalle!;
    final pct = aNum(v['porcentaje']);
    final col = supColorPuntaje(p, pct);
    final respuestas = aListaDeMapas(v['respuestas']);
    final reqs = aTexto(v['requerimientos']).trim();
    final obsGen = aTexto(v['observaciones_generales']).trim();
    final puedeEliminar = aBool(v['puede_eliminar']) || _puedeEliminar;

    final fotosUrls = <String>[];
    final fotosTitulos = <String>[];
    for (final resp in respuestas) {
      final f = aTexto(resp['foto']);
      if (f.isNotEmpty) {
        fotosUrls.add(urlDelSitio(f));
        fotosTitulos.add(aTexto(resp['titulo']));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SupInsetGroup(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              children: [
                SupAnilloPorcentaje(
                  porcentaje: pct,
                  color: col,
                  centro: supPctTxt(pct),
                  subtitulo: aTexto(v['resultado_texto']),
                  tamano: 108,
                  grosor: 11,
                  tamanoCentro: 21,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(v['codigo']).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2)),
                      const SizedBox(height: 2),
                      Text(aTexto(v['location_nombre']), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.2, color: p.label)),
                      const SizedBox(height: 4),
                      Text('${aTexto(v['supervisor_nombre'])}\n${aTexto(v['fecha'])}', style: TextStyle(fontSize: 13, color: p.label2, height: 1.35)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          SupPastilla(texto: '${aInt(v['cumple'])} cumple', clave: 'cumple'),
                          if (aInt(v['regular']) > 0) SupPastilla(texto: '${aInt(v['regular'])} reg.', clave: 'regular'),
                          if (aInt(v['no_cumple']) > 0) SupPastilla(texto: '${aInt(v['no_cumple'])} no cumple', clave: 'no_cumple'),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        if (reqs.isNotEmpty) ...[
          const SupSectionHeader('Requerimientos de la tienda'),
          SupInsetGroup(
            padding: const EdgeInsets.all(16),
            children: [Text(reqs, style: TextStyle(fontSize: 15, height: 1.4, color: p.label))],
          ),
        ],
        if (obsGen.isNotEmpty) ...[
          const SupSectionHeader('Observaciones generales'),
          SupInsetGroup(
            padding: const EdgeInsets.all(16),
            children: [Text(obsGen, style: TextStyle(fontSize: 15, height: 1.4, color: p.label))],
          ),
        ],
        SupSectionHeader('Evaluación punto por punto', derecha: '${respuestas.length}'),
        SupInsetGroup(
          children: [
            for (var i = 0; i < respuestas.length; i++) ...[
              if (i > 0) const SupSeparador(),
              _filaRespuestaDetalle(p, i, respuestas[i], fotosUrls, fotosTitulos),
            ],
          ],
        ),
        if (puedeEliminar) ...[
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('sup_btn_eliminar_visita'),
            onPressed: _eliminandoDetalle ? null : _eliminarVisitaActual,
            style: FilledButton.styleFrom(
              backgroundColor: p.redSoft,
              foregroundColor: p.redInk,
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(_eliminandoDetalle ? 'Eliminando…' : 'Eliminar este check-in', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ],
    );
  }

  Widget _filaRespuestaDetalle(
    SupPaleta p,
    int idx,
    Map<String, dynamic> resp,
    List<String> fotosUrls,
    List<String> fotosTitulos,
  ) {
    final obs = aTexto(resp['observacion']).trim();
    final foto = aTexto(resp['foto']).trim();
    final fotoUrl = foto.isNotEmpty ? urlDelSitio(foto) : '';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${idx + 1}. ${aTexto(resp['titulo'])}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.label),
                ),
              ),
              const SizedBox(width: 8),
              SupPastilla(texto: aTexto(resp['estado_texto']), clave: aTexto(resp['estado'])),
            ],
          ),
          if (obs.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(10)),
              child: Text(obs, style: TextStyle(fontSize: 13.5, color: p.label)),
            ),
          if (fotoUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: GestureDetector(
                onTap: () {
                  final inicial = fotosUrls.indexOf(fotoUrl);
                  verImagenes(
                    context,
                    [for (final u in fotosUrls) NetworkImage(u)],
                    inicial: inicial < 0 ? 0 : inicial,
                    titulos: fotosTitulos,
                  );
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    fotoUrl,
                    width: 112,
                    height: 112,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 112,
                      height: 112,
                      color: p.fill,
                      alignment: Alignment.center,
                      child: Icon(Icons.broken_image_outlined, color: p.label2),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _vistaPreguntas(SupPaleta p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tituloGrande(p, 'Preguntas'),
        if (_avisoPreguntas != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: _avisoPreguntas!.ok ? p.greenSoft : p.redSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              _avisoPreguntas!.msg,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: _avisoPreguntas!.ok ? p.greenInk : p.redInk,
              ),
            ),
          ),
        if (_cargandoPreguntas && _preguntas.isEmpty)
          SupInsetGroup(
            padding: const EdgeInsets.all(28),
            children: [Center(child: CircularProgressIndicator(color: p.tint))],
          )
        else if (_errorPreguntas != null && _preguntas.isEmpty)
          _cajaError(p, _errorPreguntas!, _cargarPreguntas)
        else ...[
          SupSectionHeader('Plantilla de Supervisión Master', derecha: '${_preguntas.length} activas'),
          SupInsetGroup(
            children: [
              for (var i = 0; i < _preguntas.length; i++) ...[
                if (i > 0) const SupSeparador(),
                _puedeEditarPlantilla ? _filaPreguntaEditable(p, i) : _filaPreguntaSoloLectura(p, i),
              ],
            ],
          ),
          if (_puedeEditarPlantilla) ...[
            const SizedBox(height: 14),
            FilledButton.tonal(
              key: const ValueKey('sup_preg_agregar'),
              onPressed: _guardandoPreguntas
                  ? null
                  : () {
                      setState(() {
                        _preguntas.add(_PreguntaEditable(clave: '', titulo: '', tipo: 'evaluacion'));
                      });
                    },
              style: FilledButton.styleFrom(
                backgroundColor: p.tintSoft,
                foregroundColor: p.tint,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('+ Agregar pregunta', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const ValueKey('sup_preg_guardar'),
              onPressed: _guardandoPreguntas ? null : _guardarPreguntas,
              style: FilledButton.styleFrom(
                backgroundColor: p.tint,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text(_guardandoPreguntas ? 'Guardando…' : 'Guardar cambios', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            FilledButton.tonal(
              key: const ValueKey('sup_preg_restaurar'),
              onPressed: _guardandoPreguntas ? null : _restaurarPreguntas,
              style: FilledButton.styleFrom(
                backgroundColor: p.fill,
                foregroundColor: p.label2,
                minimumSize: const Size(double.infinity, 46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Restaurar 18 preguntas base', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
            ),
          ],
        ],
      ],
    );
  }

  Widget _filaPreguntaSoloLectura(SupPaleta p, int idx) {
    final item = _preguntas[idx];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(8)),
            child: Text('${idx + 1}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(item.ctrl.text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: p.label)),
          ),
          const SizedBox(width: 8),
          SupPastilla(texto: item.tipo == 'observacion' ? 'Reporte libre' : 'Evaluación', clave: item.tipo == 'observacion' ? 'texto' : 'pend'),
        ],
      ),
    );
  }

  Widget _filaPreguntaEditable(SupPaleta p, int idx) {
    final item = _preguntas[idx];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                margin: const EdgeInsets.only(top: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  '${idx + 1}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: ValueKey('sup_preg_txt_$idx'),
                  controller: item.ctrl,
                  maxLength: 255,
                  minLines: 1,
                  maxLines: 3,
                  style: TextStyle(fontSize: 15, color: p.label),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Escribe la pregunta…',
                    hintStyle: TextStyle(color: p.label3),
                    isDense: true,
                    filled: true,
                    fillColor: p.card2,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(width: 38),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(10)),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: ValueKey('sup_preg_tipo_$idx'),
                      value: item.tipo,
                      isExpanded: true,
                      dropdownColor: p.card,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.label),
                      items: const [
                        DropdownMenuItem(value: 'evaluacion', child: Text('Evaluación')),
                        DropdownMenuItem(value: 'observacion', child: Text('Reporte libre')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => item.tipo = v);
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                key: ValueKey('sup_preg_up_$idx'),
                tooltip: 'Subir',
                onPressed: idx == 0
                    ? null
                    : () => setState(() {
                          final tmp = _preguntas[idx];
                          _preguntas[idx] = _preguntas[idx - 1];
                          _preguntas[idx - 1] = tmp;
                        }),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_upward_rounded, size: 19),
              ),
              IconButton(
                key: ValueKey('sup_preg_down_$idx'),
                tooltip: 'Bajar',
                onPressed: idx >= _preguntas.length - 1
                    ? null
                    : () => setState(() {
                          final tmp = _preguntas[idx];
                          _preguntas[idx] = _preguntas[idx + 1];
                          _preguntas[idx + 1] = tmp;
                        }),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_downward_rounded, size: 19),
              ),
              TextButton(
                key: ValueKey('sup_preg_del_$idx'),
                onPressed: () {
                  if (_preguntas.length <= 1) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Debe quedar al menos una pregunta.')));
                    return;
                  }
                  setState(() {
                    final removed = _preguntas.removeAt(idx);
                    removed.dispose();
                  });
                },
                style: TextButton.styleFrom(
                  foregroundColor: p.redInk,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 34),
                ),
                child: const Text('Quitar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
