import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import 'agenda.dart';
import 'planificacion_diaria.dart';
import 'planificacion_diaria_plantillas.dart';
import 'ubicaciones_panel_hojas.dart' show UbicAvatarUsuario, ubicNormalizar;

const _pdiTeal = Color(0xFF0F766E);
const _pdiTealDark = Color(0xFF14B8A6);

Color _pdiAccent(FcPaleta p) => p.oscuro ? _pdiTealDark : _pdiTeal;
Color _pdiAccentSoft(FcPaleta p) => p.oscuro ? const Color(0x2E14B8A6) : const Color(0xFFF0FDFA);
Color _pdiAccentBorder(FcPaleta p) => p.oscuro ? const Color(0x5514B8A6) : const Color(0xFF99F6E4);

/// Tarjeta «Planificación diaria» en la cuadrícula de Mi panel (`#db_planificacion_diaria`).
class BotonPlanificacionDiariaPanel extends StatefulWidget {
  const BotonPlanificacionDiariaPanel({
    super.key,
    required this.api,
    required this.alTocar,
    this.vez,
  });

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonPlanificacionDiariaPanel> createState() => _BotonPlanificacionDiariaPanelState();
}

class _BotonPlanificacionDiariaPanelState extends State<BotonPlanificacionDiariaPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant BotonPlanificacionDiariaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    if (_resumen == null) {
      final cache = await widget.api.leerCache('/mi-panel/planificacion-diaria/resumen');
      if (cache != null && mounted && _resumen == null) {
        setState(() => _resumen = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/planificacion-diaria/resumen'));
      if (mounted) setState(() => _resumen = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final r = _resumen;
    final asig = r == null ? 0 : aInt(r['asignados']);
    final hoy = r == null ? 0 : aInt(r['planificaron_hoy']);
    final faltan = r == null ? 0 : aInt(r['faltan_hoy']);
    final tc = r == null ? 0 : aInt(r['tareas_cumplidas']);
    final tt = r == null ? 0 : aInt(r['tareas_total']);

    final cifra = r == null ? null : (asig > 0 ? '$hoy/$asig' : '$hoy');
    final sub = r == null
        ? 'Seguimiento del día'
        : asig == 0
            ? 'Configurar asignados'
            : faltan > 0
                ? '$faltan sin planificar hoy'
                : 'Todo el equipo planificó${tt > 0 ? ' · $tc/$tt' : ''}';
    final subColor = r == null
        ? pal.gris
        : (asig > 0 && faltan > 0)
            ? p.orangeInk
            : (asig > 0 && faltan == 0 ? p.greenInk : pal.gris);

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
                    child: const Text('📋', style: TextStyle(fontSize: 20)),
                  ),
                  const Spacer(),
                  if (cifra != null)
                    Text(
                      cifra,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: pal.tinta,
                        fontFeatures: fcTabular,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Planificación diaria',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.18),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: subColor, fontFeatures: fcTabular, height: 1.25),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Abre la hoja interactiva de «Marcar avance» directamente desde una ficha del chat.
Future<void> abrirDetallePlanificacionDesdeFicha(
  BuildContext context, {
  required Api api,
  required int planId,
  int convId = 0,
  String fecha = '',
  ValueChanged<Map<String, dynamic>>? alActualizarRegistro,
  VoidCallback? alCambiar,
}) async {
  if (planId <= 0) return;
  var cambio = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _HojaDetallePlanificacion(
      api: api,
      registroId: planId,
      convId: convId,
      alActualizarRegistro: (nuevo) {
        cambio = true;
        alActualizarRegistro?.call(nuevo);
      },
    ),
  );
  if (cambio && alActualizarRegistro == null) alCambiar?.call();
}

enum _TabPlan { dia, asignados, plantillas }

/// Dashboard nativo «Planificación diaria» en Mi panel (Apple HIG + Liquid Glass).
class PlanificacionDiariaPanelPantalla extends StatefulWidget {
  const PlanificacionDiariaPanelPantalla({
    super.key,
    required this.api,
    this.verRegistroId = 0,
    this.fechaInicial,
  });

  final Api api;
  final int verRegistroId;
  final String? fechaInicial;

  @override
  State<PlanificacionDiariaPanelPantalla> createState() => _PlanificacionDiariaPanelPantallaState();
}

class _PlanificacionDiariaPanelPantallaState extends State<PlanificacionDiariaPanelPantalla> {
  final _buscDiaCtrl = TextEditingController();
  final _buscAsigCtrl = TextEditingController();
  final _buscPlantCtrl = TextEditingController();

  _TabPlan _tab = _TabPlan.dia;
  bool _cargando = true;
  String? _error;
  Map<String, dynamic> _datos = const {};

  String _filtroEstado = 'todos';
  int? _filtroSede;
  String _filtroAsigModo = 'todos';
  int? _filtroAsigSede;
  int? _filtroPlantSede;
  int _ocupadoAsigId = 0;
  int _confirmEliminarPlantId = 0;
  int _eliminandoPlantId = 0;
  bool _abrioRegistroInicial = false;

  @override
  void initState() {
    super.initState();
    _cargarDatos(fecha: widget.fechaInicial);
  }

  @override
  void dispose() {
    _buscDiaCtrl.dispose();
    _buscAsigCtrl.dispose();
    _buscPlantCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos({String? fecha}) async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final q = <String, String>{
        if (fecha != null && fecha.isNotEmpty) 'fecha': fecha,
      };
      final d = exigirExito(await widget.api.get('/mi-panel/planificacion-diaria/datos', query: q));
      if (!mounted) return;
      setState(() {
        _datos = d;
        _cargando = false;
      });
      if (!_abrioRegistroInicial && widget.verRegistroId > 0) {
        _abrioRegistroInicial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _abrirDetalleRegistro(widget.verRegistroId);
        });
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.sinRed ? e.avisoCorto : e.mensaje;
          _cargando = false;
        });
      }
    }
  }

  Future<void> _elegirFecha() async {
    final hoyStr = txt(_datos, 'hoy');
    final actualStr = txt(_datos, 'fecha');
    final hoy = DateTime.tryParse(hoyStr) ?? DateTime.now();
    final inicial = DateTime.tryParse(actualStr) ?? hoy;
    final elegida = await showDatePicker(
      context: context,
      initialDate: inicial.isAfter(hoy) ? hoy : inicial,
      firstDate: DateTime(2025, 1, 1),
      lastDate: hoy,
      locale: const Locale('es', 'ES'),
    );
    if (elegida == null || !mounted) return;
    final ymd = '${elegida.year.toString().padLeft(4, '0')}-${elegida.month.toString().padLeft(2, '0')}-${elegida.day.toString().padLeft(2, '0')}';
    await _cargarDatos(fecha: ymd);
  }

  Future<void> _abrirNuevaPlanificacion({int colaboradorId = 0}) async {
    final gid = aInt(aMapa(_datos['grupo'])['conversacion_id']);
    final res = await abrirPlanificacionDiaria(
      context,
      api: widget.api,
      conv: gid,
      colaboradorPreseleccionado: colaboradorId,
      desdePanel: true,
    );
    if (res != null && mounted) {
      await _cargarDatos(fecha: txt(_datos, 'fecha'));
    }
  }

  Future<void> _abrirDetalleRegistro(int regId) async {
    Map<String, dynamic>? regInicial;
    String fotoInicial = '';
    String iniInicial = 'C';
    for (final t in aListaDeMapas(_datos['tarjetas'])) {
      final r = t['registro'] is Map ? aMapa(t['registro']) : null;
      if (r != null && aInt(r['id']) == regId) {
        regInicial = r;
        fotoInicial = txt(t, 'foto_url');
        iniInicial = txt(t, 'iniciales');
        break;
      }
    }

    final gid = aInt(aMapa(_datos['grupo'])['conversacion_id']);
    var recargadoEnVivo = false;
    var cambio = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _HojaDetallePlanificacion(
        api: widget.api,
        registroId: regId,
        convId: gid,
        desdePanel: true,
        registroInicial: regInicial,
        fotoUrlInicial: fotoInicial,
        inicialesInicial: iniInicial,
        alActualizarRegistro: (_) {
          cambio = true;
        },
        alGuardarEdicionCompleta: (_) {
          cambio = true;
          if (mounted) {
            recargadoEnVivo = true;
            _cargarDatos(fecha: txt(_datos, 'fecha'));
          }
        },
      ),
    );
    if (cambio && !recargadoEnVivo && mounted) {
      await _cargarDatos(fecha: txt(_datos, 'fecha'));
    }
  }

  Future<void> _alternarAsignado(int cid, bool eraAsignado) async {
    if (_ocupadoAsigId != 0 || cid <= 0) return;
    HapticFeedback.selectionClick();
    setState(() => _ocupadoAsigId = cid);
    try {
      final ruta = eraAsignado ? '/mi-panel/planificacion-diaria/quitar' : '/mi-panel/planificacion-diaria/asignar';
      final res = exigirExito(await widget.api.postJson(ruta, {
        'colaborador_id': cid,
        'fecha': txt(_datos, 'fecha'),
      }));
      if (!mounted) return;
      setState(() {
        if (res['dashboard'] is Map) _datos = aMapa(res['dashboard']);
      });
      _avisar(txt(res, 'msg').isEmpty ? 'Actualizado.' : txt(res, 'msg'));
    } on ApiError catch (e) {
      if (mounted) _avisar(e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _ocupadoAsigId = 0);
    }
  }

  Future<void> _abrirEditorPlantillaPanel(PlantillaBorradorInicial inicial) async {
    final puedeGestionar = aBool(_datos['puede_gestionar']);
    final ubics = aListaDeMapas(_datos['ubicaciones']);
    await abrirEditorPlantillaPlan(
      context,
      api: widget.api,
      todasUbicaciones: ubics,
      puedeGestionar: puedeGestionar,
      inicial: inicial,
      alMensaje: (msg) {
        if (mounted) _avisar(msg);
      },
      alSincronizar: ({
        required plantillas,
        required plantillasDashboard,
        plantillaGuardada,
        eliminadaId,
      }) {
        if (!mounted) return;
        setState(() {
          _datos = {
            ..._datos,
            'plantillas': plantillasDashboard.isNotEmpty ? plantillasDashboard : plantillas,
          };
          if (eliminadaId != null && _confirmEliminarPlantId == eliminadaId) {
            _confirmEliminarPlantId = 0;
          }
        });
      },
    );
  }

  Future<void> _eliminarPlantillaPanel(int id) async {
    if (id <= 0 || _eliminandoPlantId != 0) return;
    HapticFeedback.selectionClick();
    setState(() => _eliminandoPlantId = id);
    try {
      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/plantillas/$id/eliminar', const {}));
      if (!mounted) return;
      final nuevasDash = aListaDeMapas(res['plantillas_dashboard']);
      final nuevas = nuevasDash.isNotEmpty ? nuevasDash : aListaDeMapas(res['plantillas']);
      setState(() {
        _datos = {..._datos, 'plantillas': nuevas};
        _confirmEliminarPlantId = 0;
      });
      _avisar(txt(res, 'msg').isEmpty ? 'Plantilla eliminada.' : txt(res, 'msg'));
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _confirmEliminarPlantId = 0);
        _avisar(e.sinRed ? e.avisoCorto : e.mensaje, error: true);
      }
    } finally {
      if (mounted) setState(() => _eliminandoPlantId = 0);
    }
  }

  void _avisar(String msg, {bool error = false}) {
    final m = ScaffoldMessenger.maybeOf(context);
    if (m == null) return;
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: error ? const Color(0xFFC02119) : null,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = _pdiAccent(p);
    final puedeGestionar = aBool(_datos['puede_gestionar']);
    final esHoy = aBool(_datos['es_hoy']);
    final fechaStr = txt(_datos, 'fecha');
    final fechaCorta = esHoy
        ? 'Hoy'
        : (fechaStr.length >= 10 ? '${fechaStr.substring(8, 10)}/${fechaStr.substring(5, 7)}' : 'Fecha');
    final subFecha = _datos.isEmpty ? 'Cargando…' : '${esHoy ? 'Hoy · ' : ''}${txt(_datos, 'fecha_etiqueta')}';
    final asigTotal = aInt(aMapa(_datos['resumen'])['asignados']);
    final plantillas = normalizarPlantillasPlan(_datos['plantillas'], puedeGestionar: puedeGestionar);
    final plantTotal = plantillas.length;
    final altoContraste = MediaQuery.highContrastOf(context);

    return Scaffold(
      backgroundColor: p.bg,
      body: Stack(
        children: [
          Column(
            children: [
              FcBarraCristal(
                bordeInferior: true,
                padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 6, 12, 10),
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
                                'Planificación diaria',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.label, letterSpacing: -0.3),
                              ),
                              Text(
                                subFecha,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2),
                              ),
                            ],
                          ),
                        ),
                        if (_datos.isNotEmpty)
                          FcToque(
                            alTocar: _elegirFecha,
                            child: Container(
                              height: 36,
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                              decoration: BoxDecoration(
                                color: p.fill,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.calendar_today_rounded, size: 14, color: p.label),
                                  const SizedBox(width: 5),
                                  Text(fechaCorta, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (_cargando && _datos.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _cargando && _datos.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && _datos.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.error_outline_rounded, size: 42, color: p.red),
                                  const SizedBox(height: 10),
                                  Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.label)),
                                  const SizedBox(height: 14),
                                  FilledButton(onPressed: () => _cargarDatos(fecha: widget.fechaInicial), child: const Text('Reintentar')),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: () => _cargarDatos(fecha: txt(_datos, 'fecha')),
                            child: switch (_tab) {
                              _TabPlan.dia => _construirVistaDia(p, accent),
                              _TabPlan.asignados => _construirVistaAsignados(p, accent),
                              _TabPlan.plantillas => _construirVistaPlantillas(p, accent, plantillas, puedeGestionar),
                            },
                          ),
              ),
            ],
          ),
          if (_datos.isNotEmpty)
            Positioned(
              left: 12,
              right: 12,
              bottom: MediaQuery.paddingOf(context).bottom + 14,
              child: LayoutBuilder(
                builder: (context, box) {
                  final fabCompacto = puedeGestionar && box.maxWidth < 420;
                  return Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (puedeGestionar) ...[
                          Flexible(
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 20, offset: const Offset(0, 8))],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: BackdropFilter(
                                  filter: altoContraste ? ImageFilter.blur() : ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: altoContraste ? p.card : p.glass,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: p.glassBorder),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: _dockTab(p, label: 'Día', activo: _tab == _TabPlan.dia, onTap: () => setState(() => _tab = _TabPlan.dia)),
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: _dockTab(
                                            p,
                                            key: const Key('pdi_tab_asignados'),
                                            label: 'Asignados · $asigTotal',
                                            activo: _tab == _TabPlan.asignados,
                                            onTap: () => setState(() => _tab = _TabPlan.asignados),
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: _dockTab(
                                            p,
                                            key: const Key('pdi_tab_plantillas'),
                                            label: 'Plantillas · $plantTotal',
                                            activo: _tab == _TabPlan.plantillas,
                                            onTap: () => setState(() => _tab = _TabPlan.plantillas),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Semantics(
                          button: true,
                          label: 'Planificar',
                          child: FcToque(
                            alTocar: () => _abrirNuevaPlanificacion(),
                            child: Container(
                              key: const Key('pdi_btn_planificar_fab'),
                              width: fabCompacto ? 48 : null,
                              height: 48,
                              padding: fabCompacto ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 18),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.34), blurRadius: 16, offset: const Offset(0, 6))],
                              ),
                              child: fabCompacto
                                  ? const Icon(Icons.add_rounded, size: 23, color: Colors.white)
                                  : const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.add_rounded, size: 19, color: Colors.white),
                                        SizedBox(width: 5),
                                        Text('Planificar', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _dockTab(FcPaleta p, {Key? key, required String label, required bool activo, required VoidCallback onTap}) {
    return FcToque(
      alTocar: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        key: key,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 11.5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? p.label : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: activo ? p.bg : p.label2,
              fontFeatures: fcTabular,
            ),
          ),
        ),
      ),
    );
  }

  Widget _construirVistaDia(FcPaleta p, Color accent) {
    final tiraDias = aListaDeMapas(_datos['tira_dias']);
    final r = aMapa(_datos['resumen']);
    final esHoy = aBool(_datos['es_hoy']);
    final ubics = aListaDeMapas(_datos['ubicaciones']);
    final tarjetas = aListaDeMapas(_datos['tarjetas']);
    final q = ubicNormalizar(_buscDiaCtrl.text);

    final filtradas = tarjetas.where((c) {
      if (_filtroSede != null && aInt(c['location_id']) != _filtroSede) return false;
      final est = txt(c, 'estado_dia');
      if (_filtroEstado == 'racha_sin_hacer' && est != 'racha_sin_hacer') return false;
      if (_filtroEstado == 'sin_hacer' && aBool(c['hizo_planificacion'])) return false;
      if (_filtroEstado == 'en_progreso' && est != 'en_progreso') return false;
      if (_filtroEstado == 'cumplida' && est != 'cumplida') return false;
      if (q.isNotEmpty) {
        final hay = ubicNormalizar('${txt(c, 'nombre_completo')} ${txt(c, 'cargo')} ${txt(c, 'ubicacion_nombre')}');
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final pct = aInt(r['porcentaje_tareas']);
    final planificaron = aInt(r['planificaron']);
    final asignados = aInt(r['asignados']);
    final cumplieronTodo = aInt(r['cumplieron_todo']);
    final enProgreso = aInt(r['en_progreso']);
    final sinPlan = aInt(r['sin_planificar']);
    final racha = aInt(r['varios_dias_sin_hacer']);

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 92),
      children: [
        if (tiraDias.isNotEmpty) ...[
          SizedBox(
            height: 70,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tiraDias.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final dia = tiraDias[i];
                final activo = aBool(dia['activo']);
                final dAsig = aInt(dia['asignados']);
                final dPlan = aInt(dia['planificaron']);
                final cnt = dAsig > 0 ? '$dPlan/$dAsig' : '$dPlan';
                return FcToque(
                  alTocar: () => _cargarDatos(fecha: txt(dia, 'fecha')),
                  child: Container(
                    width: 62,
                    padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
                    decoration: BoxDecoration(
                      color: activo ? p.label : p.card,
                      borderRadius: BorderRadius.circular(14),
                      border: activo ? null : Border.all(color: p.sep.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          aBool(dia['es_hoy']) ? 'Hoy' : txt(dia, 'dia_sem'),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: activo ? p.bg.withValues(alpha: 0.8) : p.label2),
                        ),
                        Text(
                          '${aInt(dia['dia_num'])}',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: activo ? p.bg : p.label, fontFeatures: fcTabular),
                        ),
                        Text(
                          cnt,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: activo ? p.bg.withValues(alpha: 0.85) : accent, fontFeatures: fcTabular),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Hero KPI card
        FcGrupo(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: '$planificaron ',
                            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: p.label, fontFeatures: fcTabular),
                          ),
                          TextSpan(
                            text: 'de $asignados planificaron',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('$pct% cumplido', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: accent, fontFeatures: fcTabular)),
                      Text(
                        '${aInt(r['tareas_cumplidas'])} de ${aInt(r['tareas_total'])} actividades',
                        style: TextStyle(fontSize: 11.5, color: p.label2, fontFeatures: fcTabular),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (pct / 100).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: p.fill,
                  valueColor: AlwaysStoppedAnimation(pct >= 100 ? p.green : accent),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _pillStat('✓ $cumplieronTodo al 100%', p.greenSoft, p.greenInk),
                  if (enProgreso > 0) _pillStat('$enProgreso en curso', _pdiAccentSoft(p), accent),
                  if (sinPlan > 0) _pillStat('$sinPlan ${esHoy ? 'sin hacer hoy' : 'sin hacer ese día'}', p.orangeSoft, p.orangeInk),
                  if (racha > 0) _pillStat('$racha con varios días sin hacer', p.redSoft, p.redInk),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Filtros
        FcGrupo(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _buscDiaCtrl,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 14, color: p.label),
                      decoration: InputDecoration(
                        hintText: 'Buscar colaborador o sede…',
                        hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                        prefixIcon: Icon(Icons.search_rounded, size: 18, color: p.label2),
                        isDense: true,
                        filled: true,
                        fillColor: p.bg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  if (ubics.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 140),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: ubics.any((u) => aInt(u['id']) == _filtroSede) ? _filtroSede : null,
                          isExpanded: true,
                          dropdownColor: p.card,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label),
                          items: [
                            const DropdownMenuItem<int?>(value: null, child: Text('Todas las sedes', overflow: TextOverflow.ellipsis)),
                            for (final u in ubics)
                              DropdownMenuItem<int?>(value: aInt(u['id']), child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _filtroSede = v),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final it in [
                      (k: 'todos', lbl: 'Todos', n: tarjetas.length, alert: false),
                      (k: 'racha_sin_hacer', lbl: 'Varios días sin hacer', n: racha, alert: racha > 0),
                      (k: 'sin_hacer', lbl: 'Sin planificación', n: sinPlan, alert: false),
                      (k: 'en_progreso', lbl: 'En curso', n: enProgreso, alert: false),
                      (k: 'cumplida', lbl: 'Cumplidas 100%', n: cumplieronTodo, alert: false),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FcToque(
                          alTocar: () {
                            HapticFeedback.selectionClick();
                            setState(() => _filtroEstado = it.k);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _filtroEstado == it.k ? p.label : (it.alert ? p.redSoft : p.bg),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${it.lbl} ${it.n}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _filtroEstado == it.k ? p.bg : (it.alert ? p.redInk : p.label2),
                                fontFeatures: fcTabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (filtradas.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
            child: Column(
              children: [
                Text(
                  asignados == 0 && aBool(_datos['puede_gestionar'])
                      ? 'Aún no hay colaboradores asignados'
                      : 'Sin resultados para este filtro',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label),
                ),
                const SizedBox(height: 4),
                Text(
                  asignados == 0 && aBool(_datos['puede_gestionar'])
                      ? 'Toca Asignados abajo para elegir quiénes llevan planificación diaria y sumarlos al grupo.'
                      : 'Prueba con otra fecha, sede o estado.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.label2),
                ),
              ],
            ),
          )
        else
          for (final c in filtradas) ...[
            _tarjetaColaboradorDia(p, accent, c, esHoy),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _tarjetaColaboradorDia(FcPaleta p, Color accent, Map<String, dynamic> c, bool esHoy) {
    final sub = [txt(c, 'ubicacion_nombre'), txt(c, 'cargo')].where((s) => s.isNotEmpty).join(' · ');
    final hizo = aBool(c['hizo_planificacion']);
    final reg = c['registro'] is Map ? aMapa(c['registro']) : null;

    if (hizo && reg != null) {
      final total = aInt(reg['total_tareas']);
      final cumplidas = aInt(reg['tareas_cumplidas']);
      final pct = aInt(reg['porcentaje']);
      final ok = total > 0 && cumplidas >= total;
      final acomp = aListaDeMapas(reg['acompanantes']);
      final hora = txt(reg, 'hora_actualizado').isNotEmpty ? txt(reg, 'hora_actualizado') : txt(reg, 'hora_creado');

      return FcToque(
        alTocar: () => _abrirDetalleRegistro(aInt(reg['id'])),
        child: FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  UbicAvatarUsuario(
                    api: widget.api,
                    fotoUrl: txt(c, 'foto_url'),
                    iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : 'C',
                    size: 42,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(c, 'nombre_completo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label)),
                        Text(sub.isEmpty ? 'Colaborador' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _pillStat('$cumplidas/$total · $pct%', ok ? p.greenSoft : _pdiAccentSoft(p), ok ? p.greenInk : accent),
                      if (hora.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(hora, style: TextStyle(fontSize: 11, color: p.label3, fontFeatures: fcTabular)),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (pct / 100).clamp(0.0, 1.0),
                  minHeight: 5,
                  backgroundColor: p.fill,
                  valueColor: AlwaysStoppedAnimation(ok ? p.green : accent),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (acomp.isNotEmpty)
                          _miniTag(
                            p,
                            'Con ${acomp.take(2).map((a) => txt(a, 'nombre').split(' ').first).where((s) => s.isNotEmpty).join(', ')}${acomp.length > 2 ? ' +${acomp.length - 2}' : ''}',
                          ),
                        if (aBool(reg['en_agenda'])) _miniTag(p, 'En Mi agenda'),
                        if (txt(reg, 'observacion').isNotEmpty) _miniTag(p, 'Con nota'),
                      ],
                    ),
                  ),
                  Text('Abrir ›', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final dias = aInt(c['dias_sin_planificar']) > 0 ? aInt(c['dias_sin_planificar']) : 1;
    final esRacha = dias >= 2;
    final msgFalta = esRacha
        ? 'Lleva $dias días sin hacer planificación diaria'
        : (esHoy ? 'Hoy no ha hecho planificación diaria' : 'Ese día no hizo planificación diaria');
    final ultima = txt(c, 'ultima_planificacion');
    final inicioAsig = txt(c, 'fecha_inicio_asignacion');
    final detalleUlt = ultima.isNotEmpty
        ? 'Última: $ultima'
        : (inicioAsig.isNotEmpty ? 'Asignado desde $inicioAsig' : '');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: esRacha ? p.red.withValues(alpha: 0.4) : p.sep.withValues(alpha: 0.3),
          width: esRacha ? 1.2 : 0.75,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UbicAvatarUsuario(
                api: widget.api,
                fotoUrl: txt(c, 'foto_url'),
                iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : 'C',
                size: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(c, 'nombre_completo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label)),
                    Text(sub.isEmpty ? 'Colaborador' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _pillStat(esRacha ? '$dias días sin hacer' : 'Pendiente', esRacha ? p.redSoft : p.orangeSoft, esRacha ? p.redInk : p.orangeInk),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: esRacha ? p.redSoft : p.orangeSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(msgFalta, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: esRacha ? p.redInk : p.orangeInk)),
                      if (detalleUlt.isNotEmpty)
                        Text(detalleUlt, style: TextStyle(fontSize: 11.5, color: (esRacha ? p.redInk : p.orangeInk).withValues(alpha: 0.85))),
                    ],
                  ),
                ),
                if (esHoy) ...[
                  const SizedBox(width: 8),
                  FcToque(
                    alTocar: () => _abrirNuevaPlanificacion(colaboradorId: aInt(c['colaborador_id'])),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(999)),
                      child: Text('Planificar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.label)),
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

  Widget _construirVistaAsignados(FcPaleta p, Color accent) {
    final ubics = aListaDeMapas(_datos['ubicaciones']);
    final directorio = aListaDeMapas(_datos['directorio']);
    final q = ubicNormalizar(_buscAsigCtrl.text);

    final lista = directorio.where((c) {
      if (_filtroAsigSede != null && aInt(c['location_id']) != _filtroAsigSede) return false;
      final asig = aBool(c['asignado']);
      if (_filtroAsigModo == 'asignados' && !asig) return false;
      if (_filtroAsigModo == 'no_asignados' && asig) return false;
      if (q.isNotEmpty) {
        final hay = ubicNormalizar('${txt(c, 'nombre_completo')} ${txt(c, 'cargo')} ${txt(c, 'ubicacion_nombre')} ${txt(c, 'cedula')}');
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final asigA = aBool(a['asignado']) ? 0 : 1;
        final asigB = aBool(b['asignado']) ? 0 : 1;
        if (asigA != asigB) return asigA.compareTo(asigB);
        return txt(a, 'nombre_completo').compareTo(txt(b, 'nombre_completo'));
      });

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 92),
      children: [
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Equipo con planificación diaria', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label)),
              const SizedBox(height: 4),
              Text(
                'Quienes añadas aquí entran automáticamente al grupo «Planificación Diaria» y el tablero controla sus días cumplidos o pendientes.',
                style: TextStyle(fontSize: 13, color: p.label2, height: 1.35),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _buscAsigCtrl,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 14, color: p.label),
                      decoration: InputDecoration(
                        hintText: 'Buscar colaborador…',
                        hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                        prefixIcon: Icon(Icons.search_rounded, size: 18, color: p.label2),
                        isDense: true,
                        filled: true,
                        fillColor: p.bg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  if (ubics.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 140),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: ubics.any((u) => aInt(u['id']) == _filtroAsigSede) ? _filtroAsigSede : null,
                          isExpanded: true,
                          dropdownColor: p.card,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label),
                          items: [
                            const DropdownMenuItem<int?>(value: null, child: Text('Todas las sedes', overflow: TextOverflow.ellipsis)),
                            for (final u in ubics)
                              DropdownMenuItem<int?>(value: aInt(u['id']), child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _filtroAsigSede = v),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final op in const [
                    (k: 'todos', l: 'Todos'),
                    (k: 'asignados', l: 'Asignados'),
                    (k: 'no_asignados', l: 'Sin asignar'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FcToque(
                        alTocar: () => setState(() => _filtroAsigModo = op.k),
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _filtroAsigModo == op.k ? p.label : p.bg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(op.l, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _filtroAsigModo == op.k ? p.bg : p.label2)),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (lista.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
            child: Center(child: Text('Sin colaboradores para ese filtro.', style: TextStyle(color: p.label2))),
          )
        else
          for (final c in lista) ...[
            _filaAsignado(p, accent, c),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _filaAsignado(FcPaleta p, Color accent, Map<String, dynamic> c) {
    final cid = aInt(c['id']);
    final asig = aBool(c['asignado']);
    final ocupado = _ocupadoAsigId == cid;
    final sub = [txt(c, 'ubicacion_nombre'), txt(c, 'cargo')].where((s) => s.isNotEmpty).join(' · ');
    final cuentas = aListaDeMapas(c['usuarios_chat']).map((u) => txt(u, 'nombre')).where((s) => s.isNotEmpty).toList();
    final cuentasTxt = cuentas.isNotEmpty ? 'Grupo: ${cuentas.join(', ')}' : 'Usa cuenta de su sede';

    return FcGrupo(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          UbicAvatarUsuario(
            api: widget.api,
            fotoUrl: txt(c, 'foto_url'),
            iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : 'C',
            size: 42,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(c, 'nombre_completo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                Text(sub.isEmpty ? 'Activo' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2)),
                Text(cuentasTxt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.label3)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FcToque(
            habilitado: !ocupado,
            alTocar: () => _alternarAsignado(cid, asig),
            child: Container(
              key: Key('pdi_asig_btn_$cid'),
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: asig ? p.redSoft : _pdiAccentSoft(p),
                borderRadius: BorderRadius.circular(999),
              ),
              child: ocupado
                  ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: asig ? p.redInk : accent))
                  : Text(
                      asig ? 'Quitar' : '+ Añadir',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: asig ? p.redInk : accent),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirVistaPlantillas(
    FcPaleta p,
    Color accent,
    List<Map<String, dynamic>> plantillas,
    bool puedeGestionar,
  ) {
    final ubics = aListaDeMapas(_datos['ubicaciones']);
    final q = ubicNormalizar(_buscPlantCtrl.text);

    final filtradas = plantillas.where((pl) {
      final esComp = pl['es_compartida'] != false;
      final lid = aInt(pl['location_id']);
      if (_filtroPlantSede != null) {
        if (_filtroPlantSede == 0 && (!esComp || lid > 0)) return false;
        if (_filtroPlantSede == -1 && esComp) return false;
        if (_filtroPlantSede! > 0 && (!esComp || lid != _filtroPlantSede)) return false;
      }
      if (q.isNotEmpty) {
        final tareasTxt = tareasDePlantilla(pl).join(' ');
        final bolsa = ubicNormalizar('${txt(pl, 'nombre')} ${txt(pl, 'descripcion')} ${txt(pl, 'ubicacion_nombre')} $tareasTxt');
        if (!bolsa.contains(q)) return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 92),
      children: [
        FcGrupo(
          padding: const EdgeInsets.all(15),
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
                        Text('Plantillas reutilizables', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.label)),
                        const SizedBox(height: 4),
                        Text(
                          'Estandariza las actividades operativas generales o por sede para que el equipo las cargue en un toque.',
                          style: TextStyle(fontSize: 13, color: p.label2, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FcToque(
                alTocar: () => _abrirEditorPlantillaPanel(
                  PlantillaBorradorInicial(esCompartida: puedeGestionar),
                ),
                child: Container(
                  key: const Key('pdi_panel_nueva_plantilla'),
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 19, color: Colors.white),
                      SizedBox(width: 5),
                      Text('Nueva plantilla', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('pdi_panel_busc_plantillas'),
                  controller: _buscPlantCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 14, color: p.label),
                  decoration: InputDecoration(
                    hintText: 'Buscar por nombre o actividad…',
                    hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: p.label2),
                    suffixIcon: _buscPlantCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () => setState(() => _buscPlantCtrl.clear()),
                            icon: Icon(Icons.cancel_rounded, size: 18, color: p.label3),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: p.bg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(maxWidth: 150),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    value: (_filtroPlantSede == null ||
                            _filtroPlantSede == 0 ||
                            _filtroPlantSede == -1 ||
                            ubics.any((u) => aInt(u['id']) == _filtroPlantSede))
                        ? _filtroPlantSede
                        : null,
                    isExpanded: true,
                    dropdownColor: p.card,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Todas las sedes', overflow: TextOverflow.ellipsis)),
                      const DropdownMenuItem<int?>(value: 0, child: Text('Generales', overflow: TextOverflow.ellipsis)),
                      for (final u in ubics)
                        DropdownMenuItem<int?>(value: aInt(u['id']), child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis)),
                      const DropdownMenuItem<int?>(value: -1, child: Text('Personales', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _filtroPlantSede = v),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtradas.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.layers_clear_outlined, size: 34, color: p.label3),
                const SizedBox(height: 8),
                Text(
                  plantillas.isEmpty ? 'Aún no hay plantillas creadas' : 'Sin plantillas para ese filtro',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label),
                ),
                const SizedBox(height: 4),
                Text(
                  plantillas.isEmpty
                      ? 'Usa + Nueva plantilla arriba para crear el primer formato reutilizable.'
                      : 'Prueba con otra búsqueda o filtro de sede.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: p.label2),
                ),
              ],
            ),
          )
        else
          for (final pl in filtradas) ...[
            TarjetaPlantillaPlan(
              plantilla: pl,
              todasUbicaciones: ubics,
              alDuplicar: () => _abrirEditorPlantillaPanel(
                PlantillaBorradorInicial.desdeMapa(pl, puedeGestionar: puedeGestionar, duplicar: true),
              ),
              alEditar: ((aBool(pl['puede_editar']) || puedeGestionar) && aInt(pl['id']) > 0)
                  ? () => _abrirEditorPlantillaPanel(
                        PlantillaBorradorInicial.desdeMapa(pl, puedeGestionar: puedeGestionar),
                      )
                  : null,
              alPedirEliminar: ((aBool(pl['puede_editar']) || puedeGestionar) && aInt(pl['id']) > 0)
                  ? () {
                      HapticFeedback.selectionClick();
                      setState(() => _confirmEliminarPlantId = aInt(pl['id']));
                    }
                  : null,
              confirmandoEliminar: _confirmEliminarPlantId == aInt(pl['id']),
              eliminando: _eliminandoPlantId == aInt(pl['id']),
              alCancelarEliminar: () => setState(() => _confirmEliminarPlantId = 0),
              alConfirmarEliminar: () => _eliminarPlantillaPanel(aInt(pl['id'])),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _pillStat(String texto, Color fondo, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color, fontFeatures: fcTabular)),
    );
  }

  Widget _miniTag(FcPaleta p, String texto) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.label2)),
    );
  }
}

class _HojaDetallePlanificacion extends StatefulWidget {
  const _HojaDetallePlanificacion({
    required this.api,
    required this.registroId,
    this.convId = 0,
    this.desdePanel = false,
    this.registroInicial,
    this.fotoUrlInicial = '',
    this.inicialesInicial = 'C',
    this.alActualizarRegistro,
    this.alGuardarEdicionCompleta,
  });

  final Api api;
  final int registroId;
  final int convId;
  final bool desdePanel;
  final Map<String, dynamic>? registroInicial;
  final String fotoUrlInicial;
  final String inicialesInicial;
  final ValueChanged<Map<String, dynamic>>? alActualizarRegistro;
  final ValueChanged<Map<String, dynamic>>? alGuardarEdicionCompleta;

  @override
  State<_HojaDetallePlanificacion> createState() => _HojaDetallePlanificacionState();
}

class _HojaDetallePlanificacionState extends State<_HojaDetallePlanificacion> {
  Map<String, dynamic>? _reg;
  bool _cargando = false;
  bool _enviandoAgenda = false;
  String _ocupadoTareaId = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _reg = widget.registroInicial;
    if (_reg == null) _cargarRegistro();
  }

  Future<void> _cargarRegistro() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final res = exigirExito(await widget.api.get('/planificacion-diaria/registro/${widget.registroId}'));
      if (!mounted) return;
      setState(() {
        _reg = aMapa(res['registro']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.sinRed ? e.avisoCorto : e.mensaje;
          _cargando = false;
        });
      }
    }
  }

  Future<void> _alternarTarea(String tareaId) async {
    if (_ocupadoTareaId.isNotEmpty || tareaId.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _ocupadoTareaId = tareaId);
    try {
      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/registro/${widget.registroId}/tarea', {
        'tarea_id': tareaId,
      }));
      if (!mounted) return;
      if (res['registro'] is Map) {
        final nuevo = aMapa(res['registro']);
        setState(() => _reg = nuevo);
        widget.alActualizarRegistro?.call(nuevo);
      }
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.sinRed ? e.avisoCorto : e.mensaje), backgroundColor: const Color(0xFFC02119)),
        );
      }
    } finally {
      if (mounted) setState(() => _ocupadoTareaId = '');
    }
  }

  Future<void> _editarPlanificacion() async {
    final reg = _reg;
    final id = aInt(reg?['id']) > 0 ? aInt(reg?['id']) : widget.registroId;
    if (id <= 0) return;
    final conv = widget.convId > 0 ? widget.convId : aInt(reg?['chat_conversacion_id']);
    Map<String, dynamic>? guardado;
    final msg = await abrirPlanificacionDiaria(
      context,
      api: widget.api,
      conv: conv,
      editarId: id,
      desdePanel: widget.desdePanel,
      alGuardarRegistro: (nuevo) => guardado = nuevo,
    );
    if (!mounted || (msg == null && guardado == null)) return;
    if (guardado != null && guardado!.isNotEmpty) {
      setState(() => _reg = guardado);
      widget.alActualizarRegistro?.call(guardado!);
      widget.alGuardarEdicionCompleta?.call(guardado!);
    } else {
      await _cargarRegistro();
      if (mounted && _reg != null) {
        widget.alActualizarRegistro?.call(_reg!);
        widget.alGuardarEdicionCompleta?.call(_reg!);
      }
    }
  }

  Future<void> _vincularAgenda() async {
    if (_enviandoAgenda) return;
    setState(() => _enviandoAgenda = true);
    try {
      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/registro/${widget.registroId}/agenda', const {}));
      if (!mounted) return;
      if (_reg != null) {
        final copia = Map<String, dynamic>.from(_reg!)..['en_agenda'] = true;
        setState(() => _reg = copia);
        widget.alActualizarRegistro?.call(copia);
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(txt(res, 'msg').isEmpty ? 'Agregada a Mi agenda.' : txt(res, 'msg'))),
      );
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.sinRed ? e.avisoCorto : e.mensaje), backgroundColor: const Color(0xFFC02119)),
        );
      }
    } finally {
      if (mounted) setState(() => _enviandoAgenda = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = _pdiAccent(p);
    final reg = _reg ?? const <String, dynamic>{};
    final fotoUrl = txt(reg, 'reconocido_foto_url').isNotEmpty ? txt(reg, 'reconocido_foto_url') : widget.fotoUrlInicial;
    final nombre = txt(reg, 'colaborador_nombre').isNotEmpty ? txt(reg, 'colaborador_nombre') : 'Planificación diaria';
    final sub = [txt(reg, 'ubicacion_nombre'), txt(reg, 'fecha_etiqueta')].where((s) => s.isNotEmpty).join(' · ');

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: Container(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(width: 38, height: 4, decoration: BoxDecoration(color: p.fill2, borderRadius: BorderRadius.circular(999))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
              child: Row(
                children: [
                  UbicAvatarUsuario(
                    api: widget.api,
                    fotoUrl: fotoUrl,
                    iniciales: widget.inicialesInicial,
                    size: 42,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.label)),
                        if (sub.isNotEmpty)
                          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.label2)),
                      ],
                    ),
                  ),
                  FcToque(
                    alTocar: () => Navigator.of(context).pop(),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                          child: Icon(Icons.close_rounded, size: 18, color: p.label2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.sep.withValues(alpha: 0.3)),
            Expanded(
              child: _cargando
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null || _reg == null
                      ? Center(child: Text(_error ?? 'No se encontró la planificación.', style: TextStyle(color: p.label2)))
                      : _cuerpoDetalle(p, accent, reg),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cuerpoDetalle(FcPaleta p, Color accent, Map<String, dynamic> reg) {
    final tareas = aListaDeMapas(reg['tareas']);
    final acomp = aListaDeMapas(reg['acompanantes']);
    final cumplidas = aInt(reg['tareas_cumplidas']);
    final total = aInt(reg['total_tareas']);
    final pct = aInt(reg['porcentaje']);
    final obs = txt(reg, 'observacion');
    final enAgenda = aBool(reg['en_agenda']);
    final puedeEditar = reg['puede_editar'] != false && (aInt(reg['id']) > 0 || widget.registroId > 0);

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 20),
      children: [
        Row(
          children: [
            Expanded(child: Text('Toca para tachar o desmarcar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2))),
            Text('$cumplidas de $total · $pct%', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: accent, fontFeatures: fcTabular)),
          ],
        ),
        if (acomp.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in acomp)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(999)),
                  child: Text('👤 ${txt(a, 'nombre')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label2)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        for (var i = 0; i < tareas.length; i++) ...[
          if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
          _filaTareaDetalle(p, tareas[i]),
        ],
        if (obs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.sep.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Observación', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.label2)),
                const SizedBox(height: 3),
                Text(obs, style: TextStyle(fontSize: 14, color: p.label)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (puedeEditar) ...[
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton(
              key: const Key('pdi_det_btn_editar'),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _editarPlanificacion,
              child: const Text('✏️ Editar planificación', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (enAgenda)
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                side: BorderSide(color: p.sep.withValues(alpha: 0.5)),
              ),
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgendaPantalla()));
              },
              child: Text('Abrir en Mi agenda', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label)),
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _pdiAccentSoft(p),
                foregroundColor: accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: _pdiAccentBorder(p)),
                ),
                elevation: 0,
              ),
              onPressed: _enviandoAgenda ? null : _vincularAgenda,
              child: _enviandoAgenda
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: accent))
                  : const Text('+ Llevar a Mi agenda', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            ),
          ),
      ],
    );
  }

  Widget _filaTareaDetalle(FcPaleta p, Map<String, dynamic> t) {
    final tid = txt(t, 'id');
    final hecho = aBool(t['hecho']);
    final hora = txt(t, 'hora');
    final ocupado = _ocupadoTareaId == tid;

    return FcToque(
      alTocar: ocupado ? null : () => _alternarTarea(tid),
      child: Padding(
        key: Key('pdi_det_tarea_$tid'),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hecho ? p.green : Colors.transparent,
                border: Border.all(color: hecho ? p.green : p.label3, width: 2),
              ),
              child: ocupado
                  ? const Padding(padding: EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 2))
                  : (hecho ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                txt(t, 'texto'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: hecho ? p.label2 : p.label,
                  decoration: hecho ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (hecho && hora.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(hora, style: TextStyle(fontSize: 11.5, color: p.label3, fontFeatures: fcTabular)),
            ],
          ],
        ),
      ),
    );
  }
}
