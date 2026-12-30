import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import 'ubicaciones_panel_hojas.dart' show ubicNormalizar;

const _pdiTplTeal = Color(0xFF0F766E);
const _pdiTplTealDark = Color(0xFF14B8A6);

Color pdiTplAccent(FcPaleta p) => p.oscuro ? _pdiTplTealDark : _pdiTplTeal;
Color pdiTplAccentSoft(FcPaleta p) => p.oscuro ? const Color(0x2E14B8A6) : const Color(0xFFF0FDFA);
Color pdiTplAccentBorder(FcPaleta p) => p.oscuro ? const Color(0x5514B8A6) : const Color(0xFF99F6E4);

/// Resultado de sincronizar plantillas contra el servidor (`POST /planificacion-diaria/plantillas` o `.../eliminar`).
typedef AlSincronizarPlantillas = void Function({
  required List<Map<String, dynamic>> plantillas,
  required List<Map<String, dynamic>> plantillasDashboard,
  Map<String, dynamic>? plantillaGuardada,
  int? eliminadaId,
});

/// Normaliza la lista de `plantillas` devuelta por el backend, con fallback a `Formato tienda` si viene vacía
/// (por ejemplo desde caché offline anterior al despliegue de plantillas).
List<Map<String, dynamic>> normalizarPlantillasPlan(
  Object? raw, {
  List<String> tareasSugeridasFallback = const [],
  bool puedeGestionar = false,
}) {
  final lista = aListaDeMapas(raw);
  final out = <Map<String, dynamic>>[];
  for (final m in lista) {
    final tareas = limpiarLineasPlantilla(
      (m['tareas'] is List ? m['tareas'] as List : const []).map((e) => '$e').toList(),
    );
    final nombre = txt(m, 'nombre').trim();
    if (nombre.isEmpty || tareas.isEmpty) continue;
    final lid = aInt(m['location_id']);
    final esComp = m.containsKey('es_compartida') ? aBool(m['es_compartida']) : true;
    out.add({
      'id': aInt(m['id']),
      'nombre': nombre,
      'descripcion': txt(m, 'descripcion').trim(),
      'location_id': esComp && lid > 0 ? lid : null,
      'ubicacion_nombre': esComp && lid > 0 && txt(m, 'ubicacion_nombre').trim().isNotEmpty
          ? txt(m, 'ubicacion_nombre').trim()
          : null,
      'tareas': tareas,
      'total_tareas': tareas.length,
      'es_compartida': esComp,
      'es_base': aBool(m['es_base']),
      'es_propia': aBool(m['es_propia']),
      'puede_editar': m.containsKey('puede_editar') ? aBool(m['puede_editar']) : puedeGestionar,
      'orden': aInt(m['orden']),
    });
  }

  if (out.isEmpty) {
    final baseTareas = limpiarLineasPlantilla(tareasSugeridasFallback);
    if (baseTareas.isNotEmpty) {
      out.add({
        'id': -1,
        'nombre': 'Formato tienda',
        'descripcion': 'Actividades operativas diarias de tienda',
        'location_id': null,
        'ubicacion_nombre': null,
        'tareas': baseTareas,
        'total_tareas': baseTareas.length,
        'es_compartida': true,
        'es_base': true,
        'es_propia': false,
        'puede_editar': puedeGestionar,
        'orden': 1,
      });
    }
  }
  return out;
}

/// Ordena las plantillas priorizando:
/// 1. `location_id == sedeSeleccionada` (cuando hay sede activa),
/// 2. generales (`es_compartida == true && location_id == null`),
/// 3. personales (`es_compartida == false`),
/// 4. otras sedes.
List<Map<String, dynamic>> ordenarPlantillasParaSede(
  List<Map<String, dynamic>> plantillas,
  int? sedeSeleccionada,
) {
  int rango(Map<String, dynamic> pl) {
    final esComp = pl['es_compartida'] != false;
    final lid = aInt(pl['location_id']);
    if (esComp && sedeSeleccionada != null && sedeSeleccionada > 0 && lid == sedeSeleccionada) {
      return 0;
    }
    if (esComp && lid <= 0) return 1;
    if (!esComp) return 2;
    return 3;
  }

  final copia = List<Map<String, dynamic>>.from(plantillas);
  copia.sort((a, b) {
    final r = rango(a).compareTo(rango(b));
    if (r != 0) return r;
    final o = aInt(a['orden']).compareTo(aInt(b['orden']));
    if (o != 0) return o;
    return aInt(a['id']).compareTo(aInt(b['id']));
  });
  return copia;
}

/// Parte textos pegados o escritos en una o varias líneas (`\n`), limpia viñetas comunes y deduplica sin distinguir mayúsculas.
List<String> limpiarLineasPlantilla(Iterable<String> crudas, {int max = 40}) {
  final vistos = <String>{};
  final out = <String>[];
  for (final bloque in crudas) {
    for (final lineaRaw in bloque.split(RegExp(r'\r?\n'))) {
      var limpio = lineaRaw.trim();
      limpio = limpio.replaceFirst(RegExp(r'^(?:[-•*▪◦]+|\d+[.)])\s+'), '').trim();
      if (limpio.isEmpty) continue;
      if (limpio.length > 180) limpio = limpio.substring(0, 180).trim();
      final clave = limpio.toLowerCase();
      if (vistos.add(clave)) {
        out.add(limpio);
        if (out.length >= max) return out;
      }
    }
  }
  return out;
}

List<String> tareasDePlantilla(Map<String, dynamic> pl) {
  final raw = pl['tareas'];
  if (raw is! List) return const [];
  return raw.map((e) => '$e'.trim()).where((s) => s.isNotEmpty).toList();
}

/// Etiqueta e icono del alcance de una plantilla (`Todas las sedes` / `Sede: X` / `Personal`).
({IconData icono, String texto, bool esPersonal, bool esSede}) alcanceDePlantilla(
  Map<String, dynamic> pl,
  List<Map<String, dynamic>> ubicaciones,
) {
  final esComp = pl['es_compartida'] != false;
  if (!esComp) {
    return (icono: Icons.lock_outline_rounded, texto: 'Personal', esPersonal: true, esSede: false);
  }
  final lid = aInt(pl['location_id']);
  if (lid > 0) {
    var nom = txt(pl, 'ubicacion_nombre').trim();
    if (nom.isEmpty) {
      final ub = ubicaciones.cast<Map<String, dynamic>?>().firstWhere(
            (u) => aInt(u?['id']) == lid,
            orElse: () => null,
          );
      if (ub != null) nom = txt(ub, 'nombre').trim();
    }
    return (
      icono: Icons.storefront_rounded,
      texto: nom.isNotEmpty ? 'Sede: $nom' : 'Sede #$lid',
      esPersonal: false,
      esSede: true,
    );
  }
  return (icono: Icons.public_rounded, texto: 'Todas las sedes', esPersonal: false, esSede: false);
}

/// Datos iniciales para precargar el editor de una plantilla (nueva, edición, duplicado o desde lista actual).
class PlantillaBorradorInicial {
  const PlantillaBorradorInicial({
    this.id = 0,
    this.nombre = '',
    this.descripcion = '',
    this.tareas = const [],
    this.esCompartida = false,
    this.locationId,
    this.puedeEliminar = false,
  });

  final int id;
  final String nombre;
  final String descripcion;
  final List<String> tareas;
  final bool esCompartida;
  final int? locationId;
  final bool puedeEliminar;

  factory PlantillaBorradorInicial.desdeMapa(
    Map<String, dynamic> pl, {
    required bool puedeGestionar,
    bool duplicar = false,
  }) {
    final idOrig = aInt(pl['id']);
    final nombreOrig = txt(pl, 'nombre').trim();
    final esCompOrig = pl['es_compartida'] != false;
    final lidOrig = aInt(pl['location_id']) > 0 ? aInt(pl['location_id']) : null;
    final puedeEd = aBool(pl['puede_editar']) || puedeGestionar;
    return PlantillaBorradorInicial(
      id: (!duplicar && idOrig > 0) ? idOrig : 0,
      nombre: duplicar ? '$nombreOrig (copia)' : nombreOrig,
      descripcion: txt(pl, 'descripcion').trim(),
      tareas: tareasDePlantilla(pl),
      esCompartida: puedeGestionar ? esCompOrig : false,
      locationId: (puedeGestionar && esCompOrig) ? lidOrig : null,
      puedeEliminar: !duplicar && idOrig > 0 && puedeEd,
    );
  }
}

/// Abre la hoja estilo iOS (con grabber) de Plantillas en `PlanificacionDiariaPantalla`:
/// soporta modo lista y modo editor dentro de una sola hoja modal (Apple HIG `sheets.md`: no apilar hojas).
Future<void> abrirHojaPlantillasPlan(
  BuildContext context, {
  required Api api,
  required List<Map<String, dynamic>> plantillasIniciales,
  required List<Map<String, dynamic>> todasUbicaciones,
  required bool puedeGestionar,
  required int? sedeSeleccionada,
  required List<String> tareasActuales,
  required ValueChanged<Map<String, dynamic>> alCargarPlantilla,
  required AlSincronizarPlantillas alSincronizar,
  PlantillaBorradorInicial? editorInicial,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaPlantillasPlan(
      api: api,
      plantillasIniciales: plantillasIniciales,
      todasUbicaciones: todasUbicaciones,
      puedeGestionar: puedeGestionar,
      sedeSeleccionada: sedeSeleccionada,
      tareasActuales: tareasActuales,
      alCargarPlantilla: alCargarPlantilla,
      alSincronizar: alSincronizar,
      editorInicial: editorInicial,
      soloEditor: false,
    ),
  );
}

/// Abre directamente el editor de plantilla (nueva, duplicada o edición) desde la pestaña `Plantillas` del Tablero.
Future<void> abrirEditorPlantillaPlan(
  BuildContext context, {
  required Api api,
  required List<Map<String, dynamic>> todasUbicaciones,
  required bool puedeGestionar,
  required PlantillaBorradorInicial inicial,
  required AlSincronizarPlantillas alSincronizar,
  ValueChanged<String>? alMensaje,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaPlantillasPlan(
      api: api,
      plantillasIniciales: const [],
      todasUbicaciones: todasUbicaciones,
      puedeGestionar: puedeGestionar,
      sedeSeleccionada: inicial.locationId,
      tareasActuales: const [],
      alCargarPlantilla: (_) {},
      alSincronizar: alSincronizar,
      alMensajeExterno: alMensaje,
      editorInicial: inicial,
      soloEditor: true,
    ),
  );
}

class _HojaPlantillasPlan extends StatefulWidget {
  const _HojaPlantillasPlan({
    required this.api,
    required this.plantillasIniciales,
    required this.todasUbicaciones,
    required this.puedeGestionar,
    required this.sedeSeleccionada,
    required this.tareasActuales,
    required this.alCargarPlantilla,
    required this.alSincronizar,
    required this.soloEditor,
    this.editorInicial,
    this.alMensajeExterno,
  });

  final Api api;
  final List<Map<String, dynamic>> plantillasIniciales;
  final List<Map<String, dynamic>> todasUbicaciones;
  final bool puedeGestionar;
  final int? sedeSeleccionada;
  final List<String> tareasActuales;
  final ValueChanged<Map<String, dynamic>> alCargarPlantilla;
  final AlSincronizarPlantillas alSincronizar;
  final bool soloEditor;
  final PlantillaBorradorInicial? editorInicial;
  final ValueChanged<String>? alMensajeExterno;

  @override
  State<_HojaPlantillasPlan> createState() => _HojaPlantillasPlanState();
}

class _HojaPlantillasPlanState extends State<_HojaPlantillasPlan> {
  late List<Map<String, dynamic>> _plantillas = ordenarPlantillasParaSede(
    widget.plantillasIniciales,
    widget.sedeSeleccionada,
  );
  PlantillaBorradorInicial? _editando;
  final _buscCtrl = TextEditingController();
  String? _avisoBanner;
  bool _avisoEsError = false;

  @override
  void initState() {
    super.initState();
    _editando = widget.editorInicial;
  }

  @override
  void dispose() {
    _buscCtrl.dispose();
    super.dispose();
  }

  void _mostrarAviso(String msg, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _avisoBanner = msg;
      _avisoEsError = error;
    });
  }

  void _abrirEditor(PlantillaBorradorInicial b) {
    HapticFeedback.selectionClick();
    setState(() {
      _avisoBanner = null;
      _editando = b;
    });
  }

  void _nuevoVacio() {
    _abrirEditor(PlantillaBorradorInicial(
      esCompartida: widget.puedeGestionar,
      locationId: widget.puedeGestionar ? widget.sedeSeleccionada : null,
    ));
  }

  void _guardarListaActualComoPlantilla() {
    _abrirEditor(PlantillaBorradorInicial(
      tareas: limpiarLineasPlantilla(widget.tareasActuales),
      esCompartida: false,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    final enEditor = _editando != null;

    return Padding(
      padding: EdgeInsets.only(bottom: teclado),
      child: FractionallySizedBox(
        heightFactor: 0.90,
        child: Container(
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // Grabber Apple HIG (`sheets.md › Mobile`)
              Container(
                width: double.infinity,
                color: p.card,
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                alignment: Alignment.center,
                child: Semantics(
                  label: 'Desliza hacia abajo para cerrar',
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.fill2,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: enEditor
                      ? _VistaEditorPlantilla(
                          key: ValueKey('editor_${_editando!.id}_${_editando!.nombre}'),
                          api: widget.api,
                          inicial: _editando!,
                          todasUbicaciones: widget.todasUbicaciones,
                          puedeGestionar: widget.puedeGestionar,
                          esRaiz: widget.soloEditor || widget.editorInicial != null,
                          alCancelar: () {
                            if (widget.soloEditor || widget.editorInicial != null) {
                              Navigator.of(context).pop();
                            } else {
                              setState(() => _editando = null);
                            }
                          },
                          alCompletar: ({
                            required plantillas,
                            required plantillasDashboard,
                            required msg,
                            plantillaGuardada,
                            eliminadaId,
                          }) {
                            final norm = normalizarPlantillasPlan(
                              plantillas,
                              puedeGestionar: widget.puedeGestionar,
                            );
                            final normDash = normalizarPlantillasPlan(
                              plantillasDashboard.isNotEmpty ? plantillasDashboard : plantillas,
                              puedeGestionar: widget.puedeGestionar,
                            );
                            widget.alSincronizar(
                              plantillas: norm,
                              plantillasDashboard: normDash,
                              plantillaGuardada: plantillaGuardada,
                              eliminadaId: eliminadaId,
                            );
                            widget.alMensajeExterno?.call(msg);
                            if (widget.soloEditor || widget.editorInicial != null) {
                              Navigator.of(context).pop();
                              return;
                            }
                            setState(() {
                              _plantillas = ordenarPlantillasParaSede(norm, widget.sedeSeleccionada);
                              _editando = null;
                            });
                            _mostrarAviso(msg);
                          },
                        )
                      : _construirModoLista(p),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirModoLista(FcPaleta p) {
    final accent = pdiTplAccent(p);
    final accentSoft = pdiTplAccentSoft(p);
    final accentBorder = pdiTplAccentBorder(p);
    final q = ubicNormalizar(_buscCtrl.text);

    final filtradas = _plantillas.where((pl) {
      if (q.isEmpty) return true;
      final tareasTxt = tareasDePlantilla(pl).join(' ');
      final bolsa = ubicNormalizar('${txt(pl, 'nombre')} ${txt(pl, 'descripcion')} ${txt(pl, 'ubicacion_nombre')} $tareasTxt');
      return bolsa.contains(q);
    }).toList();

    return Column(
      key: const ValueKey('lista_plantillas'),
      children: [
        Container(
          color: p.card,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Row(
            children: [
              Semantics(
                button: true,
                label: 'Cerrar plantillas',
                child: FcToque(
                  alTocar: () => Navigator.of(context).pop(),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                    child: Text('Cerrar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label)),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text('Plantillas', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label)),
                    Text(
                      '${_plantillas.length} ${_plantillas.length == 1 ? 'disponible' : 'disponibles'}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                    ),
                  ],
                ),
              ),
              FcToque(
                alTocar: _nuevoVacio,
                child: Container(
                  key: const Key('pdi_sheet_nueva_plantilla'),
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(999)),
                  child: const Text('+ Nueva', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
        if (_avisoBanner != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _avisoEsError ? p.redSoft : p.greenSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _avisoBanner!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: _avisoEsError ? p.redInk : p.greenInk,
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 20),
            children: [
              if (widget.tareasActuales.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: accentSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accentBorder),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.bookmark_add_outlined, size: 20, color: accent),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Guardar lista actual como plantilla',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.label),
                            ),
                            Text(
                              'Reutiliza tus ${widget.tareasActuales.length} ${widget.tareasActuales.length == 1 ? 'actividad' : 'actividades'} de hoy cuando quieras.',
                              style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FcToque(
                        alTocar: _guardarListaActualComoPlantilla,
                        child: Container(
                          key: const Key('pdi_sheet_guardar_actual'),
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(999)),
                          child: const Text('Guardar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_plantillas.length > 2) ...[
                TextField(
                  controller: _buscCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 14, color: p.label),
                  decoration: InputDecoration(
                    hintText: 'Buscar plantilla o actividad…',
                    hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: p.label2),
                    suffixIcon: _buscCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () => setState(() => _buscCtrl.clear()),
                            icon: Icon(Icons.cancel_rounded, size: 18, color: p.label3),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: p.card,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (filtradas.isEmpty)
                FcGrupo(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                  child: Column(
                    children: [
                      Icon(Icons.layers_clear_outlined, size: 34, color: p.label3),
                      const SizedBox(height: 8),
                      Text(
                        _plantillas.isEmpty ? 'Aún no hay plantillas creadas' : 'Sin plantillas para esa búsqueda',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Toca + Nueva arriba para crear un formato de actividades.',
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
                    todasUbicaciones: widget.todasUbicaciones,
                    alCargar: () {
                      widget.alCargarPlantilla(pl);
                      Navigator.of(context).pop();
                    },
                    alDuplicar: () => _abrirEditor(
                      PlantillaBorradorInicial.desdeMapa(pl, puedeGestionar: widget.puedeGestionar, duplicar: true),
                    ),
                    alEditar: (aBool(pl['puede_editar']) && aInt(pl['id']) > 0)
                        ? () => _abrirEditor(
                              PlantillaBorradorInicial.desdeMapa(pl, puedeGestionar: widget.puedeGestionar),
                            )
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Tarjeta reutilizable de una plantilla (tanto en la hoja de la herramienta como en la pestaña `Plantillas` del Tablero).
class TarjetaPlantillaPlan extends StatelessWidget {
  const TarjetaPlantillaPlan({
    super.key,
    required this.plantilla,
    required this.todasUbicaciones,
    this.alCargar,
    required this.alDuplicar,
    this.alEditar,
    this.alPedirEliminar,
    this.confirmandoEliminar = false,
    this.eliminando = false,
    this.alCancelarEliminar,
    this.alConfirmarEliminar,
  });

  final Map<String, dynamic> plantilla;
  final List<Map<String, dynamic>> todasUbicaciones;
  final VoidCallback? alCargar;
  final VoidCallback alDuplicar;
  final VoidCallback? alEditar;
  final VoidCallback? alPedirEliminar;
  final bool confirmandoEliminar;
  final bool eliminando;
  final VoidCallback? alCancelarEliminar;
  final VoidCallback? alConfirmarEliminar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = pdiTplAccent(p);
    final accentSoft = pdiTplAccentSoft(p);
    final accentBorder = pdiTplAccentBorder(p);

    final id = aInt(plantilla['id']);
    final nombre = txt(plantilla, 'nombre');
    final desc = txt(plantilla, 'descripcion');
    final tareas = tareasDePlantilla(plantilla);
    final alc = alcanceDePlantilla(plantilla, todasUbicaciones);
    final preview = tareas.take(4).toList();
    final rest = tareas.length - preview.length;

    final alcBg = alc.esPersonal
        ? p.fill
        : (alc.esSede ? accentSoft : p.tintSoft);
    final alcInk = alc.esPersonal
        ? p.label2
        : (alc.esSede ? accent : p.tint);

    return FcGrupo(
      padding: const EdgeInsets.all(14),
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label),
                          ),
                        ),
                        if (aBool(plantilla['es_base'])) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                            child: Text('Base', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: p.label2)),
                          ),
                        ],
                      ],
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.label2)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(999)),
                child: Text(
                  '${tareas.length} ${tareas.length == 1 ? 'actividad' : 'actividades'}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.label2, fontFeatures: fcTabular),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: alcBg, borderRadius: BorderRadius.circular(999)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(alc.icono, size: 13, color: alcInk),
                    const SizedBox(width: 4),
                    Text(alc.texto, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: alcInk)),
                  ],
                ),
              ),
            ],
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in preview)
                  Container(
                    constraints: const BoxConstraints(maxWidth: 220),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.sep.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      t,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label),
                    ),
                  ),
                if (rest > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
                    decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      '+$rest más',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (confirmandoEliminar)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: p.redSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '¿Eliminar esta plantilla?',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.redInk),
                    ),
                  ),
                  FcToque(
                    habilitado: !eliminando,
                    alTocar: alCancelarEliminar,
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(999)),
                      child: Text('Cancelar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FcToque(
                    habilitado: !eliminando,
                    alTocar: alConfirmarEliminar,
                    child: Container(
                      key: Key('pdi_panel_confirm_del_$id'),
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(999)),
                      child: eliminando
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Sí, eliminar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (alCargar != null)
                  FcToque(
                    alTocar: alCargar,
                    child: Container(
                      key: Key('pdi_tpl_cargar_$id'),
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: accentBorder),
                      ),
                      child: Text(
                        '+ Cargar actividades',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent),
                      ),
                    ),
                  ),
                FcToque(
                  alTocar: alDuplicar,
                  child: Container(
                    key: Key('pdi_tpl_duplicar_$id'),
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(999)),
                    child: Text('Duplicar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label)),
                  ),
                ),
                if (alEditar != null)
                  FcToque(
                    alTocar: alEditar,
                    child: Container(
                      key: Key('pdi_tpl_editar_$id'),
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(999)),
                      child: Text('Editar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label)),
                    ),
                  ),
                if (alPedirEliminar != null)
                  FcToque(
                    alTocar: alPedirEliminar,
                    child: Container(
                      key: Key('pdi_panel_del_$id'),
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(999)),
                      child: Text('Eliminar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.redInk)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _VistaEditorPlantilla extends StatefulWidget {
  const _VistaEditorPlantilla({
    super.key,
    required this.api,
    required this.inicial,
    required this.todasUbicaciones,
    required this.puedeGestionar,
    required this.esRaiz,
    required this.alCancelar,
    required this.alCompletar,
  });

  final Api api;
  final PlantillaBorradorInicial inicial;
  final List<Map<String, dynamic>> todasUbicaciones;
  final bool puedeGestionar;
  final bool esRaiz;
  final VoidCallback alCancelar;
  final void Function({
    required List<Map<String, dynamic>> plantillas,
    required List<Map<String, dynamic>> plantillasDashboard,
    required String msg,
    Map<String, dynamic>? plantillaGuardada,
    int? eliminadaId,
  }) alCompletar;

  @override
  State<_VistaEditorPlantilla> createState() => _VistaEditorPlantillaState();
}

class _VistaEditorPlantillaState extends State<_VistaEditorPlantilla> {
  late final TextEditingController _nombreCtrl = TextEditingController(text: widget.inicial.nombre);
  late final TextEditingController _descCtrl = TextEditingController(text: widget.inicial.descripcion);
  final TextEditingController _nuevaActCtrl = TextEditingController();

  late final List<String> _tareas = List<String>.from(widget.inicial.tareas);
  late bool _esCompartida = widget.puedeGestionar ? widget.inicial.esCompartida : false;
  late int? _locationId = (widget.puedeGestionar && widget.inicial.esCompartida) ? widget.inicial.locationId : null;

  bool _guardando = false;
  bool _eliminando = false;
  bool _confirmandoEliminar = false;
  String? _errorLocal;

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _descCtrl.dispose();
    _nuevaActCtrl.dispose();
    super.dispose();
  }

  /// Valor unificado para el selector `Disponible para`:
  /// `-1` = Solo para mi cuenta (`es_compartida = false`),
  /// `0`  = Todas las sedes (`es_compartida = true, location_id = null`),
  /// `>0` = Sede específica (`es_compartida = true, location_id = id`).
  int get _valorAlcance {
    if (!widget.puedeGestionar || !_esCompartida) return -1;
    if (_locationId != null && _locationId! > 0 && widget.todasUbicaciones.any((u) => aInt(u['id']) == _locationId)) {
      return _locationId!;
    }
    return 0;
  }

  void _cambiarAlcance(int? val) {
    if (val == null || !widget.puedeGestionar) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (val < 0) {
        _esCompartida = false;
        _locationId = null;
      } else if (val == 0) {
        _esCompartida = true;
        _locationId = null;
      } else {
        _esCompartida = true;
        _locationId = val;
      }
    });
  }

  void _anadirLineasPendientes({bool silencioso = false}) {
    final raw = _nuevaActCtrl.text;
    if (raw.trim().isEmpty) return;
    final nuevas = limpiarLineasPlantilla([raw], max: 40);
    if (nuevas.isEmpty) return;

    final existentes = _tareas.map((t) => t.toLowerCase().trim()).toSet();
    var sumadas = 0;
    setState(() {
      _errorLocal = null;
      for (final n in nuevas) {
        if (_tareas.length >= 40) break;
        if (existentes.add(n.toLowerCase())) {
          _tareas.add(n);
          sumadas++;
        }
      }
      _nuevaActCtrl.clear();
    });
    if (sumadas > 0) {
      HapticFeedback.selectionClick();
    } else if (!silencioso) {
      setState(() => _errorLocal = 'Esa actividad ya está en la plantilla.');
    }
  }

  void _mover(int idx, int delta) {
    final dest = idx + delta;
    if (idx < 0 || idx >= _tareas.length || dest < 0 || dest >= _tareas.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      final item = _tareas.removeAt(idx);
      _tareas.insert(dest, item);
    });
  }

  Future<void> _guardar() async {
    if (_guardando || _eliminando) return;
    if (_nuevaActCtrl.text.trim().isNotEmpty) {
      _anadirLineasPendientes(silencioso: true);
    }

    final nombre = _nombreCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    if (nombre.length < 2) {
      setState(() => _errorLocal = 'Escribe un nombre de al menos 2 caracteres.');
      return;
    }
    if (_tareas.isEmpty) {
      setState(() => _errorLocal = 'Añade al menos 1 actividad a la plantilla.');
      return;
    }

    setState(() {
      _guardando = true;
      _errorLocal = null;
    });

    try {
      final payload = <String, dynamic>{
        if (widget.inicial.id > 0) 'id': widget.inicial.id,
        'nombre': nombre,
        'descripcion': desc,
        'tareas': _tareas,
        'es_compartida': widget.puedeGestionar ? _esCompartida : false,
        'location_id': (widget.puedeGestionar && _esCompartida) ? _locationId : null,
      };
      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/plantillas', payload));
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      final msg = txt(res, 'msg').isEmpty
          ? (widget.inicial.id > 0 ? 'Plantilla actualizada.' : 'Plantilla guardada.')
          : txt(res, 'msg');
      widget.alCompletar(
        plantillas: aListaDeMapas(res['plantillas']),
        plantillasDashboard: aListaDeMapas(res['plantillas_dashboard']),
        plantillaGuardada: res['plantilla'] is Map ? aMapa(res['plantilla']) : null,
        msg: msg,
      );
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _errorLocal = e.sinRed ? e.avisoCorto : e.mensaje);
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminar() async {
    final id = widget.inicial.id;
    if (id <= 0 || _eliminando || _guardando) return;
    setState(() {
      _eliminando = true;
      _errorLocal = null;
    });
    try {
      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/plantillas/$id/eliminar', const {}));
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      final msg = txt(res, 'msg').isEmpty ? 'Plantilla eliminada.' : txt(res, 'msg');
      widget.alCompletar(
        plantillas: aListaDeMapas(res['plantillas']),
        plantillasDashboard: aListaDeMapas(res['plantillas_dashboard']),
        eliminadaId: id,
        msg: msg,
      );
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _errorLocal = e.sinRed ? e.avisoCorto : e.mensaje;
          _confirmandoEliminar = false;
        });
      }
    } finally {
      if (mounted) setState(() => _eliminando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = pdiTplAccent(p);
    final esEdicion = widget.inicial.id > 0;

    return Column(
      children: [
        // Barra superior estilo Apple Sheet (`Cancelar` / `Atrás` a la izquierda, `Guardar` prominente a la derecha)
        Container(
          color: p.card,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Row(
            children: [
              FcToque(
                habilitado: !_guardando && !_eliminando,
                alTocar: widget.alCancelar,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!widget.esRaiz) ...[
                        Icon(Icons.arrow_back_ios_new_rounded, size: 13, color: p.label),
                        const SizedBox(width: 3),
                      ],
                      Text(
                        widget.esRaiz ? 'Cancelar' : 'Atrás',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  esEdicion ? 'Editar plantilla' : 'Nueva plantilla',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label),
                ),
              ),
              FcToque(
                habilitado: !_guardando && !_eliminando,
                alTocar: _guardar,
                child: Container(
                  key: const Key('pdi_tpl_editor_guardar'),
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(999)),
                  child: _guardando
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Guardar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
        if (_errorLocal != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(_errorLocal!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.redInk)),
          ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.paddingOf(context).bottom + 24),
            children: [
              FcGrupo(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nombre', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.label)),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('pdi_tpl_inp_nombre'),
                      controller: _nombreCtrl,
                      maxLength: 120,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.label),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'Ej. Apertura de tienda, Cierre administrativo…',
                        hintStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: p.label3),
                        filled: true,
                        fillColor: p.bg,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Descripción (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.label)),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('pdi_tpl_inp_desc'),
                      controller: _descCtrl,
                      maxLength: 255,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(fontSize: 14, color: p.label),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'Breve nota sobre cuándo usar este formato…',
                        hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                        filled: true,
                        fillColor: p.bg,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Disponible para', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.label)),
                    const SizedBox(height: 6),
                    if (widget.puedeGestionar)
                      Container(
                        key: const Key('pdi_tpl_alcance'),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _valorAlcance,
                            isExpanded: true,
                            dropdownColor: p.card,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                            items: [
                              const DropdownMenuItem<int>(
                                value: 0,
                                child: Text('🌐 Todas las sedes', overflow: TextOverflow.ellipsis),
                              ),
                              for (final ub in widget.todasUbicaciones)
                                DropdownMenuItem<int>(
                                  value: aInt(ub['id']),
                                  child: Text('🏬 Sede: ${txt(ub, 'nombre')}', overflow: TextOverflow.ellipsis),
                                ),
                              const DropdownMenuItem<int>(
                                value: -1,
                                child: Text('🔒 Solo para mi cuenta', overflow: TextOverflow.ellipsis),
                              ),
                            ],
                            onChanged: _cambiarAlcance,
                          ),
                        ),
                      )
                    else
                      Container(
                        key: const Key('pdi_tpl_alcance'),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 16, color: p.label2),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Solo para mi cuenta (plantilla personal)',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label2),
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
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Actividades', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                        ),
                        Text(
                          '${_tareas.length} / 40',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent, fontFeatures: fcTabular),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Puedes escribir una actividad o pegar varias líneas a la vez.',
                      style: TextStyle(fontSize: 12, color: p.label2),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('pdi_tpl_inp_actividad'),
                            controller: _nuevaActCtrl,
                            minLines: 1,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.label),
                            decoration: InputDecoration(
                              hintText: 'Añadir actividad (o pegar lista)…',
                              hintStyle: TextStyle(fontSize: 13.5, color: p.label3),
                              filled: true,
                              fillColor: p.bg,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FcToque(
                          habilitado: _tareas.length < 40,
                          alTocar: _anadirLineasPendientes,
                          child: Container(
                            key: const Key('pdi_tpl_btn_anadir_act'),
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: p.label, borderRadius: BorderRadius.circular(12)),
                            child: Text('Añadir', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.bg)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_tareas.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            'Aún no has agregado actividades a esta plantilla.',
                            style: TextStyle(fontSize: 13, color: p.label2),
                          ),
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (var i = 0; i < _tareas.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: p.bg, shape: BoxShape.circle),
                                    child: Text(
                                      '${i + 1}',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.label2, fontFeatures: fcTabular),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _tareas[i],
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label),
                                    ),
                                  ),
                                  Semantics(
                                    button: true,
                                    label: 'Subir actividad',
                                    child: FcToque(
                                      habilitado: i > 0,
                                      alTocar: () => _mover(i, -1),
                                      child: SizedBox(
                                        key: Key('pdi_tpl_up_$i'),
                                        width: 34,
                                        height: 38,
                                        child: Icon(
                                          Icons.keyboard_arrow_up_rounded,
                                          size: 20,
                                          color: i > 0 ? p.label2 : p.label3.withValues(alpha: 0.35),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Semantics(
                                    button: true,
                                    label: 'Bajar actividad',
                                    child: FcToque(
                                      habilitado: i < _tareas.length - 1,
                                      alTocar: () => _mover(i, 1),
                                      child: SizedBox(
                                        key: Key('pdi_tpl_down_$i'),
                                        width: 34,
                                        height: 38,
                                        child: Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 20,
                                          color: i < _tareas.length - 1 ? p.label2 : p.label3.withValues(alpha: 0.35),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Semantics(
                                    button: true,
                                    label: 'Quitar actividad',
                                    child: FcToque(
                                      alTocar: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _tareas.removeAt(i));
                                      },
                                      child: SizedBox(
                                        key: Key('pdi_tpl_del_act_$i'),
                                        width: 34,
                                        height: 38,
                                        child: Icon(Icons.close_rounded, size: 18, color: p.redInk),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  key: const Key('pdi_tpl_btn_guardar_pie'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  onPressed: (_guardando || _eliminando) ? null : _guardar,
                  child: _guardando
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                      : Text(esEdicion ? 'Guardar cambios' : 'Guardar plantilla'),
                ),
              ),
              if (widget.inicial.puedeEliminar && esEdicion) ...[
                const SizedBox(height: 12),
                if (_confirmandoEliminar)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.redSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '¿Eliminar esta plantilla de forma permanente?',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.redInk),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FcToque(
                                habilitado: !_eliminando,
                                alTocar: () => setState(() => _confirmandoEliminar = false),
                                child: Container(
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(12)),
                                  child: Text('Cancelar', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FcToque(
                                habilitado: !_eliminando,
                                alTocar: _eliminar,
                                child: Container(
                                  key: const Key('pdi_tpl_btn_confirmar_eliminar'),
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(12)),
                                  child: _eliminando
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                      : const Text('Sí, eliminar', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                else
                  Center(
                    child: FcToque(
                      habilitado: !_guardando && !_eliminando,
                      alTocar: () {
                        HapticFeedback.selectionClick();
                        setState(() => _confirmandoEliminar = true);
                      },
                      child: Container(
                        key: const Key('pdi_tpl_btn_eliminar'),
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        child: Text(
                          'Eliminar plantilla',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.redInk),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
