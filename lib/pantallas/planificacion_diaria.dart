import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import 'planificacion_diaria_panel.dart';
import 'planificacion_diaria_plantillas.dart';
import 'ubicaciones_panel_hojas.dart' show UbicAvatarUsuario, ubicNormalizar;

const _pdiTeal = Color(0xFF0F766E);
const _pdiTealDark = Color(0xFF14B8A6);

Color _pdiAccent(FcPaleta p) => p.oscuro ? _pdiTealDark : _pdiTeal;
Color _pdiAccentSoft(FcPaleta p) => p.oscuro ? const Color(0x2E14B8A6) : const Color(0xFFF0FDFA);
Color _pdiAccentBorder(FcPaleta p) => p.oscuro ? const Color(0x5514B8A6) : const Color(0xFF99F6E4);

/// Convierte un objeto `registro` devuelto por `/planificacion-diaria/guardar`, `/registro/{id}` o `/tarea`
/// al formato exacto de `snapshot` que consume `TarjetaPlanificacionDiaria` en el chat.
Map<String, dynamic> snapshotPlanificacionDesdeRegistro(
  Map<String, dynamic> reg, {
  Map<String, dynamic> previo = const {},
}) {
  final planId = aInt(reg['id']) > 0 ? aInt(reg['id']) : (aInt(reg['plan_id']) > 0 ? aInt(reg['plan_id']) : aInt(previo['plan_id']));
  final tareas = aListaDeMapas(reg['tareas']);
  final total = reg.containsKey('total_tareas') ? aInt(reg['total_tareas']) : tareas.length;
  final cumplidas = reg.containsKey('tareas_cumplidas')
      ? aInt(reg['tareas_cumplidas'])
      : tareas.where((t) => aBool(t['hecho'])).length;
  final pct = reg.containsKey('porcentaje')
      ? aInt(reg['porcentaje'])
      : (total > 0 ? ((cumplidas / total) * 100).round() : 0);
  final colabNombre = txt(reg, 'colaborador_nombre').isNotEmpty
      ? txt(reg, 'colaborador_nombre')
      : (txt(previo, 'colaborador_nombre').isNotEmpty ? txt(previo, 'colaborador_nombre') : 'Colaborador');
  final ubicacion = reg.containsKey('ubicacion_nombre')
      ? txt(reg, 'ubicacion_nombre')
      : (reg.containsKey('ubicacion') ? txt(reg, 'ubicacion') : txt(previo, 'ubicacion'));
  final fechaHumana = txt(reg, 'fecha_etiqueta').isNotEmpty
      ? txt(reg, 'fecha_etiqueta')
      : (txt(reg, 'fecha_humana').isNotEmpty ? txt(reg, 'fecha_humana') : txt(previo, 'fecha_humana'));
  final hora = txt(reg, 'hora_actualizado').isNotEmpty
      ? txt(reg, 'hora_actualizado')
      : (txt(reg, 'hora_creado').isNotEmpty
          ? txt(reg, 'hora_creado')
          : (txt(reg, 'hora').isNotEmpty ? txt(reg, 'hora') : txt(previo, 'hora')));
  final foto = txt(reg, 'reconocido_foto_url').isNotEmpty
      ? txt(reg, 'reconocido_foto_url')
      : (txt(reg, 'colaborador_foto').isNotEmpty ? txt(reg, 'colaborador_foto') : txt(previo, 'colaborador_foto'));

  return <String, dynamic>{
    ...previo,
    'titulo': 'Planificación diaria',
    'push': '📋 $colabNombre · $cumplidas/$total tareas${ubicacion.isNotEmpty ? ' · $ubicacion' : ''}',
    if (planId > 0) 'plan_id': planId,
    if (txt(reg, 'fecha').isNotEmpty) 'fecha': txt(reg, 'fecha'),
    if (fechaHumana.isNotEmpty) 'fecha_humana': fechaHumana,
    if (hora.isNotEmpty) 'hora': hora,
    if (aInt(reg['colaborador_id']) > 0) 'colaborador_id': aInt(reg['colaborador_id']),
    'colaborador_nombre': colabNombre,
    if (reg.containsKey('colaborador_cargo')) 'colaborador_cargo': txt(reg, 'colaborador_cargo'),
    if (foto.isNotEmpty) 'colaborador_foto': foto,
    if (txt(reg, 'reconocido_metodo').isNotEmpty) 'reconocido_metodo': txt(reg, 'reconocido_metodo'),
    'ubicacion': ubicacion,
    if (reg.containsKey('acompanantes')) 'acompanantes': reg['acompanantes'] ?? const [],
    'tareas': tareas,
    'total_tareas': total,
    'tareas_cumplidas': cumplidas,
    'porcentaje': pct,
    'observacion': reg.containsKey('observacion') ? txt(reg, 'observacion') : txt(previo, 'observacion'),
  };
}

/// Abre la herramienta nativa «Planificación diaria» (desde el ⊞ del chat, ficha o Mi panel).
/// Devuelve el mensaje de confirmación si se publicó/actualizó algo, o null si se canceló.
Future<String?> abrirPlanificacionDiaria(
  BuildContext context, {
  required Api api,
  int conv = 0,
  int editarId = 0,
  int colaboradorPreseleccionado = 0,
  bool desdePanel = false,
  ValueChanged<Map<String, dynamic>>? alGuardarRegistro,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => PlanificacionDiariaPantalla(
        api: api,
        conv: conv,
        editarId: editarId,
        colaboradorPreseleccionado: colaboradorPreseleccionado,
        desdePanel: desdePanel,
        alGuardarRegistro: alGuardarRegistro,
      ),
    ),
  );
}

class _TareaPlan {
  _TareaPlan({
    required this.id,
    required this.texto,
    this.hecho = false,
    this.hora,
  });

  final String id;
  String texto;
  bool hecho;
  String? hora;

  Map<String, dynamic> toJson() => {
        'id': id,
        'texto': texto,
        'hecho': hecho,
        'hora': hora,
      };
}

/// Herramienta nativa «Planificación diaria» (Apple HIG + Emil Kowalski, sin cámara ni soportes).
class PlanificacionDiariaPantalla extends StatefulWidget {
  const PlanificacionDiariaPantalla({
    super.key,
    required this.api,
    this.conv = 0,
    this.editarId = 0,
    this.colaboradorPreseleccionado = 0,
    this.desdePanel = false,
    this.alGuardarRegistro,
  });

  final Api api;
  final int conv;
  final int editarId;
  final int colaboradorPreseleccionado;
  final bool desdePanel;
  final ValueChanged<Map<String, dynamic>>? alGuardarRegistro;

  @override
  State<PlanificacionDiariaPantalla> createState() => _PlanificacionDiariaPantallaState();
}

class _PlanificacionDiariaPantallaState extends State<PlanificacionDiariaPantalla> {
  final _scrollCtrl = ScrollController();
  final _nuevaTareaCtrl = TextEditingController();
  final _editarTareaCtrl = TextEditingController();
  final _editarTareaFocus = FocusNode();
  final _obsCtrl = TextEditingController();

  bool _cargando = true;
  bool _guardando = false;
  String? _error;

  String _hoyEtiqueta = '';
  String _fechaEditar = '';
  String _fechaEditarEtiqueta = '';
  int _convId = 0;
  int _usuarioId = 0;
  bool _puedeVerPanel = false;
  bool _puedeGestionar = false;

  List<Map<String, dynamic>> _ubicaciones = const [];
  List<Map<String, dynamic>> _todasUbicaciones = const [];
  List<Map<String, dynamic>> _colaboradores = const [];
  List<String> _tareasSugeridas = const [];
  List<Map<String, dynamic>> _plantillas = const [];
  int? _plantillaActivaId;

  Map<String, dynamic>? _colaborador;
  int? _locationId;
  String _ubicacionNombre = '';
  final List<int> _acompanantesIds = [];
  final Map<int, int> _freqCompSrv = {};
  Map<int, int> _freqRespLocal = {};
  Map<int, int> _freqCompLocal = {};

  final List<_TareaPlan> _tareas = [];
  String? _editandoTareaId;
  List<String> _pendientesAnteriores = const [];
  List<String> _soportesExistentes = const [];
  int _planHoyId = 0;
  bool _agregarAgenda = true;
  bool _reenviarFicha = false;
  int _seqTarea = 0;

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _nuevaTareaCtrl.dispose();
    _editarTareaCtrl.dispose();
    _editarTareaFocus.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  String _uidTarea() {
    _seqTarea++;
    return 'pt_${DateTime.now().millisecondsSinceEpoch}_$_seqTarea';
  }

  Future<void> _cargarFrecuenciasLocales(int uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _freqRespLocal = _parseMapaInt(prefs.getString('pdi_freq_resp_$uid'));
      _freqCompLocal = _parseMapaInt(prefs.getString('pdi_freq_comp_$uid'));
    } catch (_) {
      // Sin persistencia local en pruebas o entorno restringido.
    }
  }

  Map<int, int> _parseMapaInt(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final dec = jsonDecode(raw);
      if (dec is! Map) return {};
      final out = <int, int>{};
      dec.forEach((k, v) {
        final id = int.tryParse('$k') ?? 0;
        final n = aInt(v);
        if (id > 0 && n > 0) out[id] = n;
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _sumarFrecuenciaLocal(String prefijo, List<int> ids) async {
    if (_usuarioId <= 0 || ids.isEmpty) return;
    final mapa = prefijo == 'resp' ? _freqRespLocal : _freqCompLocal;
    for (final id in ids) {
      if (id > 0) mapa[id] = (mapa[id] ?? 0) + 1;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final enc = jsonEncode({for (final e in mapa.entries) '${e.key}': e.value});
      await prefs.setString('pdi_freq_${prefijo}_$_usuarioId', enc);
    } catch (_) {}
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final q = <String, String>{
        if (widget.conv > 0) 'conv': '${widget.conv}',
        if (widget.editarId > 0) 'editar': '${widget.editarId}',
        if (widget.colaboradorPreseleccionado > 0 && widget.editarId <= 0)
          'colaborador_id': '${widget.colaboradorPreseleccionado}',
      };
      final d = exigirExito(await widget.api.get('/planificacion-diaria/inicio', query: q));
      _hoyEtiqueta = txt(d, 'hoy_etiqueta');
      _convId = aInt(d['conv_id']);
      _usuarioId = aInt(d['usuario_id']);
      _puedeVerPanel = aBool(d['puede_ver_panel']);
      _puedeGestionar = aBool(d['puede_gestionar']);
      _ubicaciones = aListaDeMapas(d['ubicaciones']);
      final todasUb = aListaDeMapas(d['todas_ubicaciones']);
      _todasUbicaciones = todasUb.isNotEmpty ? todasUb : _ubicaciones;
      _colaboradores = aListaDeMapas(d['colaboradores']);
      _tareasSugeridas = (d['tareas_sugeridas'] is List ? d['tareas_sugeridas'] as List : const [])
          .map((e) => '$e'.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      _plantillas = normalizarPlantillasPlan(
        d['plantillas'],
        tareasSugeridasFallback: _tareasSugeridas,
        puedeGestionar: _puedeGestionar,
      );

      _freqCompSrv.clear();
      for (final c in _colaboradores) {
        final cid = aInt(c['id']);
        final fc = aInt(c['frecuencia_comp']);
        if (cid > 0 && fc > 0) _freqCompSrv[cid] = fc;
      }

      await _cargarFrecuenciasLocales(_usuarioId);

      final vinc = d['colaborador_vinculado'] is Map ? aMapa(d['colaborador_vinculado']) : null;
      if (vinc != null && aInt(vinc['id']) > 0) {
        _colaborador = vinc;
        final lid = aInt(vinc['location_id']);
        if (lid > 0) {
          _locationId = lid;
          _ubicacionNombre = txt(vinc, 'ubicacion_nombre');
        }
      }
      if (_locationId == null && _ubicaciones.length == 1) {
        _locationId = aInt(_ubicaciones.first['id']);
        _ubicacionNombre = txt(_ubicaciones.first, 'nombre');
      }
      _asegurarPlantillaActivaParaSede(forzarMejorDeSede: true);

      _pendientesAnteriores = (d['pendientes_anteriores'] is List ? d['pendientes_anteriores'] as List : const [])
          .map((e) => '$e'.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      final regEditar = d['registro_editar'] is Map
          ? aMapa(d['registro_editar'])
          : (widget.editarId > 0 && d['plan_hoy'] is Map ? aMapa(d['plan_hoy']) : null);

      if (regEditar != null && regEditar.isNotEmpty) {
        _fechaEditar = txt(regEditar, 'fecha');
        _fechaEditarEtiqueta = txt(regEditar, 'fecha_etiqueta');
        final cidEd = aInt(regEditar['colaborador_id']);
        if (cidEd > 0 && aInt(_colaborador?['id']) != cidEd) {
          final encontrado = _colaboradores.cast<Map<String, dynamic>?>().firstWhere(
                (c) => aInt(c?['id']) == cidEd,
                orElse: () => null,
              );
          _colaborador = encontrado != null
              ? Map<String, dynamic>.from(encontrado)
              : {
                  'id': cidEd,
                  'nombre_completo': txt(regEditar, 'colaborador_nombre').isNotEmpty
                      ? txt(regEditar, 'colaborador_nombre')
                      : 'Colaborador',
                  'cargo': txt(regEditar, 'colaborador_cargo'),
                  'location_id': aInt(regEditar['location_id']) > 0 ? aInt(regEditar['location_id']) : null,
                  'ubicacion_nombre': txt(regEditar, 'ubicacion_nombre'),
                  'foto_url': txt(regEditar, 'reconocido_foto_url'),
                };
        }
        _aplicarPlanExistente(regEditar);
        _asegurarPlantillaActivaParaSede();
      } else {
        final preId = aInt(d['colaborador_preseleccionado']) > 0
            ? aInt(d['colaborador_preseleccionado'])
            : widget.colaboradorPreseleccionado;

        if (preId > 0 && aInt(_colaborador?['id']) != preId) {
          final pre = _colaboradores.cast<Map<String, dynamic>?>().firstWhere(
                (c) => aInt(c?['id']) == preId,
                orElse: () => null,
              );
          if (mounted) setState(() => _cargando = false);
          if (pre != null) {
            await _seleccionarResponsable(pre);
            return;
          }
        } else if (d['plan_hoy'] is Map) {
          _aplicarPlanExistente(aMapa(d['plan_hoy']));
        }
      }

      if (mounted) setState(() => _cargando = false);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.sinRed ? e.avisoCorto : e.mensaje;
          _cargando = false;
        });
      }
    }
  }

  void _aplicarPlanExistente(Map<String, dynamic>? plan) {
    _editandoTareaId = null;
    if (plan == null || plan.isEmpty) {
      _planHoyId = 0;
      _reenviarFicha = false;
      _soportesExistentes = const [];
      return;
    }
    _planHoyId = aInt(plan['id']);
    if (txt(plan, 'fecha').isNotEmpty && widget.editarId > 0 && _fechaEditar.isEmpty) {
      _fechaEditar = txt(plan, 'fecha');
    }
    if (txt(plan, 'fecha_etiqueta').isNotEmpty && widget.editarId > 0 && _fechaEditarEtiqueta.isEmpty) {
      _fechaEditarEtiqueta = txt(plan, 'fecha_etiqueta');
    }
    final lid = aInt(plan['location_id']);
    if (lid > 0) {
      _locationId = lid;
      _ubicacionNombre = txt(plan, 'ubicacion_nombre');
    } else if (txt(plan, 'ubicacion_nombre').isNotEmpty) {
      _ubicacionNombre = txt(plan, 'ubicacion_nombre');
    }
    _tareas
      ..clear()
      ..addAll(aListaDeMapas(plan['tareas']).map((t) => _TareaPlan(
            id: txt(t, 'id').isEmpty ? _uidTarea() : txt(t, 'id'),
            texto: txt(t, 'texto'),
            hecho: aBool(t['hecho']),
            hora: txt(t, 'hora').isEmpty ? null : txt(t, 'hora'),
          )));
    _acompanantesIds
      ..clear()
      ..addAll(aListaDeMapas(plan['acompanantes']).map((a) => aInt(a['id'])).where((id) => id > 0));
    _obsCtrl.text = txt(plan, 'observacion');
    _agregarAgenda = plan['en_agenda'] != false;
    final rawSop = plan['soportes'] is List ? plan['soportes'] as List : const [];
    _soportesExistentes = rawSop
        .map((s) => s is Map ? txt(aMapa(s), 'ruta') : '$s'.trim())
        .where((r) => r.isNotEmpty)
        .toList();
  }

  Future<void> _seleccionarResponsable(Map<String, dynamic> c) async {
    final cid = aInt(c['id']);
    if (cid <= 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _colaborador = {
        'id': cid,
        'nombre_completo': txt(c, 'nombre_completo'),
        'iniciales': txt(c, 'iniciales'),
        'cargo': txt(c, 'cargo'),
        'location_id': aInt(c['location_id']) > 0 ? aInt(c['location_id']) : null,
        'ubicacion_nombre': txt(c, 'ubicacion_nombre'),
        'foto_url': txt(c, 'foto_url'),
      };
      _acompanantesIds.remove(cid);
      final lid = aInt(c['location_id']);
      if (lid > 0) {
        _locationId = lid;
        _ubicacionNombre = txt(c, 'ubicacion_nombre');
        _asegurarPlantillaActivaParaSede();
      }
    });

    try {
      final d = exigirExito(await widget.api.get('/planificacion-diaria/estado-colaborador', query: {
        'colaborador_id': '$cid',
        if (_fechaEditar.isNotEmpty) 'fecha': _fechaEditar,
      }));
      if (!mounted || aInt(_colaborador?['id']) != cid) return;
      setState(() {
        final fc = aMapa(d['frecuencias_companeros']);
        if (fc.isNotEmpty) {
          _freqCompSrv.clear();
          fc.forEach((k, v) {
            final id = int.tryParse(k) ?? 0;
            final n = aInt(v);
            if (id > 0 && n > 0) _freqCompSrv[id] = n;
          });
        }
        _pendientesAnteriores = (d['pendientes_anteriores'] is List ? d['pendientes_anteriores'] as List : const [])
            .map((e) => '$e'.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (d['plan_hoy'] is Map) {
          _aplicarPlanExistente(aMapa(d['plan_hoy']));
          _avisar(_fechaEditar.isNotEmpty ? 'Planificación existente cargada.' : 'Planificación de hoy cargada.');
        } else if (widget.editarId > 0) {
          // Si está corrigiendo el responsable de una planificación existente y el nuevo colaborador aún no tiene plan ese día,
          // conserva el registro y las actividades que está editando.
          _planHoyId = widget.editarId;
        } else {
          _aplicarPlanExistente(null);
        }
      });
    } catch (_) {
      // Mantiene la selección local si no hay red.
    }
  }

  int _puntajeResponsable(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    var s = aInt(c['frecuencia_resp']) * 12 + (_freqRespLocal[id] ?? 0) * 10;
    if (aBool(c['en_mi_sede'])) s += 8;
    if (aBool(c['asignado'])) s += 4;
    return s;
  }

  int _puntajeCompanero(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final fSrv = _freqCompSrv[id] ?? aInt(c['frecuencia_comp']);
    final fLoc = _freqCompLocal[id] ?? 0;
    final locActual = _locationId ?? aInt(_colaborador?['location_id']);
    var s = fSrv * 12 + fLoc * 8;
    if (locActual > 0 && aInt(c['location_id']) == locActual) {
      s += 9;
    } else if (aBool(c['en_mi_sede'])) {
      s += 6;
    }
    if (aBool(c['asignado'])) s += 2;
    return s;
  }

  void _alternarCompanero(int cid) {
    if (cid <= 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_acompanantesIds.contains(cid)) {
        _acompanantesIds.remove(cid);
      } else {
        _acompanantesIds.add(cid);
        _sumarFrecuenciaLocal('comp', [cid]);
      }
    });
  }

  void _agregarTareaTexto(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return;
    final existe = _tareas.any((x) => x.texto.toLowerCase() == t.toLowerCase());
    if (existe) {
      _avisar('Esa actividad ya está en tu lista.');
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _tareas.add(_TareaPlan(id: _uidTarea(), texto: t)));
  }

  void _iniciarEdicionTarea(_TareaPlan t) {
    if (_editandoTareaId != null && _editandoTareaId != t.id) {
      _confirmarEdicionTareaActiva(silencioso: true);
    }
    HapticFeedback.selectionClick();
    setState(() {
      _editandoTareaId = t.id;
      _editarTareaCtrl.text = t.texto;
      _editarTareaCtrl.selection = TextSelection.collapsed(offset: t.texto.length);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editandoTareaId == t.id) {
        _editarTareaFocus.requestFocus();
      }
    });
  }

  bool _confirmarEdicionTareaActiva({bool silencioso = false}) {
    final activoId = _editandoTareaId;
    if (activoId == null) return true;
    final idx = _tareas.indexWhere((x) => x.id == activoId);
    if (idx < 0) {
      setState(() => _editandoTareaId = null);
      return true;
    }
    final nuevo = _editarTareaCtrl.text.trim();
    if (nuevo.isEmpty) {
      if (silencioso) {
        setState(() => _editandoTareaId = null);
        return true;
      }
      _avisar('La actividad no puede quedar vacía.', error: true);
      return false;
    }
    final duplicada = _tareas.asMap().entries.any(
          (e) => e.key != idx && e.value.texto.trim().toLowerCase() == nuevo.toLowerCase(),
        );
    if (duplicada) {
      if (silencioso) {
        setState(() => _editandoTareaId = null);
        return true;
      }
      _avisar('Esa actividad ya está en tu lista.', error: true);
      return false;
    }
    setState(() {
      _tareas[idx].texto = nuevo;
      _editandoTareaId = null;
    });
    return true;
  }

  List<Map<String, dynamic>> _plantillasRapidasParaSede() {
    final ord = ordenarPlantillasParaSede(_plantillas, _locationId);
    final aplicables = ord.where((pl) {
      final esComp = pl['es_compartida'] != false;
      if (!esComp) return true;
      final lid = aInt(pl['location_id']);
      if (lid <= 0) return true;
      return _locationId != null && _locationId! > 0 && lid == _locationId;
    }).toList();
    return (aplicables.isNotEmpty ? aplicables : ord).take(6).toList();
  }

  void _asegurarPlantillaActivaParaSede({bool forzarMejorDeSede = false}) {
    final rapidas = _plantillasRapidasParaSede();
    if (rapidas.isEmpty) {
      _plantillaActivaId = _plantillas.isNotEmpty ? aInt(_plantillas.first['id']) : null;
      return;
    }
    if (forzarMejorDeSede || _plantillaActivaId == null) {
      _plantillaActivaId = aInt(rapidas.first['id']);
      return;
    }
    final actual = _plantillas.cast<Map<String, dynamic>?>().firstWhere(
          (pl) => aInt(pl?['id']) == _plantillaActivaId,
          orElse: () => null,
        );
    if (actual == null) {
      _plantillaActivaId = aInt(rapidas.first['id']);
      return;
    }
    final actualLoc = aInt(actual['location_id']);
    if (actual['es_compartida'] != false && actualLoc > 0 && _locationId != actualLoc) {
      _plantillaActivaId = aInt(rapidas.first['id']);
    }
  }

  void _usarPlantilla(Map<String, dynamic> pl) {
    final lista = tareasDePlantilla(pl);
    final existentes = _tareas.map((t) => t.texto.toLowerCase().trim()).toSet();
    var sumadas = 0;
    setState(() {
      _plantillaActivaId = aInt(pl['id']);
      for (final s in lista) {
        if (existentes.add(s.toLowerCase().trim())) {
          _tareas.add(_TareaPlan(id: _uidTarea(), texto: s));
          sumadas++;
        }
      }
    });
    HapticFeedback.selectionClick();
    final nom = txt(pl, 'nombre').isEmpty ? 'Formato' : txt(pl, 'nombre');
    _avisar(
      sumadas > 0
          ? '$nom cargado ($sumadas ${sumadas == 1 ? 'actividad' : 'actividades'}).'
          : 'Ya tienes «$nom» en tu lista.',
    );
  }

  Future<void> _abrirPlantillas({PlantillaBorradorInicial? editorInicial}) async {
    await abrirHojaPlantillasPlan(
      context,
      api: widget.api,
      plantillasIniciales: _plantillas,
      todasUbicaciones: _todasUbicaciones.isNotEmpty ? _todasUbicaciones : _ubicaciones,
      puedeGestionar: _puedeGestionar,
      sedeSeleccionada: _locationId,
      tareasActuales: _tareas.map((t) => t.texto).toList(),
      editorInicial: editorInicial,
      alCargarPlantilla: _usarPlantilla,
      alSincronizar: ({
        required plantillas,
        required plantillasDashboard,
        plantillaGuardada,
        eliminadaId,
      }) {
        if (!mounted) return;
        setState(() {
          _plantillas = normalizarPlantillasPlan(
            plantillas,
            tareasSugeridasFallback: _tareasSugeridas,
            puedeGestionar: _puedeGestionar,
          );
          if (plantillaGuardada != null && aInt(plantillaGuardada['id']) > 0) {
            _plantillaActivaId = aInt(plantillaGuardada['id']);
          } else if (eliminadaId != null && eliminadaId == _plantillaActivaId) {
            _plantillaActivaId = null;
            _asegurarPlantillaActivaParaSede(forzarMejorDeSede: true);
          } else {
            _asegurarPlantillaActivaParaSede();
          }
        });
      },
    );
  }

  void _traerPendientesAnteriores() {
    final existentes = _tareas.map((t) => t.texto.toLowerCase().trim()).toSet();
    var sumadas = 0;
    setState(() {
      for (final s in _pendientesAnteriores) {
        if (existentes.add(s.toLowerCase().trim())) {
          _tareas.add(_TareaPlan(id: _uidTarea(), texto: s));
          sumadas++;
        }
      }
    });
    HapticFeedback.selectionClick();
    if (sumadas > 0) _avisar('Se añadieron $sumadas pendientes.');
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    final cid = aInt(_colaborador?['id']);
    if (cid <= 0) {
      _avisar('Toca quién realiza la planificación arriba.', error: true);
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      }
      return;
    }

    if (_editandoTareaId != null) {
      if (_editarTareaCtrl.text.trim().isEmpty) {
        setState(() => _editandoTareaId = null);
      } else if (!_confirmarEdicionTareaActiva()) {
        return;
      }
    }

    final pendiente = _nuevaTareaCtrl.text.trim();
    if (pendiente.isNotEmpty) {
      _agregarTareaTexto(pendiente);
      _nuevaTareaCtrl.clear();
    }
    if (_tareas.isEmpty) {
      _avisar('Añade al menos una actividad para hoy.', error: true);
      return;
    }

    setState(() => _guardando = true);
    await _sumarFrecuenciaLocal('resp', [cid]);
    if (_acompanantesIds.isNotEmpty) {
      await _sumarFrecuenciaLocal('comp', _acompanantesIds);
    }

    try {
      final ubicSel = _locationId == null
          ? null
          : _ubicaciones.cast<Map<String, dynamic>?>().firstWhere(
                (u) => aInt(u?['id']) == _locationId,
                orElse: () => null,
              );
      final ubicNom = ubicSel != null ? txt(ubicSel, 'nombre') : _ubicacionNombre;
      final regIdEnviar = _planHoyId > 0 ? _planHoyId : widget.editarId;

      final res = exigirExito(await widget.api.postJson('/planificacion-diaria/guardar', {
        'conv': _convId,
        if (regIdEnviar > 0) 'registro_id': regIdEnviar,
        if (_fechaEditar.isNotEmpty) 'fecha': _fechaEditar,
        'colaborador_id': cid,
        if (_locationId != null && _locationId! > 0) 'location_id': _locationId,
        if (ubicNom.isNotEmpty) 'ubicacion_nombre': ubicNom,
        'acompanantes': _acompanantesIds,
        'tareas': _tareas.map((t) => t.toJson()).toList(),
        'observacion': _obsCtrl.text.trim(),
        'agregar_agenda': _agregarAgenda ? 1 : 0,
        'reenviar_ficha': _reenviarFicha ? 1 : 0,
        'soportes_existentes': _soportesExistentes,
      }));

      final msg = txt(res, 'msg').isEmpty ? 'Planificación publicada.' : txt(res, 'msg');
      if (res['registro'] is Map) {
        final regGuardado = aMapa(res['registro']);
        _aplicarPlanExistente(regGuardado);
        widget.alGuardarRegistro?.call(regGuardado);
      }
      _reenviarFicha = false;
      ChatsEstado.sondearActivo();

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _avisar(msg);
      Navigator.of(context).pop<String>(msg);
    } on ApiError catch (e) {
      if (mounted) _avisar(e.sinRed ? e.avisoCorto : e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _avisar(String msg, {bool error = false}) {
    final m = ScaffoldMessenger.maybeOf(context);
    if (m == null) return;
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 86),
        backgroundColor: error ? const Color(0xFFC02119) : null,
      ));
  }

  Future<void> _abrirSelectorPersonas({required bool esResponsable}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _HojaPersonasPlan(
        api: widget.api,
        esResponsable: esResponsable,
        colaboradores: _colaboradores,
        actualId: aInt(_colaborador?['id']),
        seleccionados: _acompanantesIds,
        puntaje: esResponsable ? _puntajeResponsable : _puntajeCompanero,
        esFrecuente: (c) {
          final id = aInt(c['id']);
          return esResponsable
              ? (aInt(c['frecuencia_resp']) > 0 || (_freqRespLocal[id] ?? 0) > 0)
              : ((_freqCompSrv[id] ?? aInt(c['frecuencia_comp'])) > 0 || (_freqCompLocal[id] ?? 0) > 0);
        },
        alElegirResponsable: (c) {
          Navigator.of(ctx).pop();
          _seleccionarResponsable(c);
        },
        alAlternarCompanero: (cid) => _alternarCompanero(cid),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = _pdiAccent(p);
    final accentSoft = _pdiAccentSoft(p);
    final accentBorder = _pdiAccentBorder(p);

    final totalTareas = _tareas.length;
    final hechas = _tareas.where((t) => t.hecho).length;
    final pct = totalTareas > 0 ? ((hechas / totalTareas) * 100).round() : 0;
    final todoListo = totalTareas > 0 && hechas == totalTareas;

    final enModoEditar = widget.editarId > 0;
    final subtituloFecha = (enModoEditar && _fechaEditarEtiqueta.isNotEmpty)
        ? _fechaEditarEtiqueta
        : _hoyEtiqueta;
    final etiquetaBotonGuardar = enModoEditar
        ? 'Guardar cambios'
        : (_planHoyId > 0 ? 'Actualizar planificación' : 'Publicar planificación');

    return Scaffold(
      backgroundColor: p.bg,
      body: Column(
        children: [
          FcBarraCristal(
            bordeInferior: true,
            padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 6, 12, 10),
            child: Row(
              children: [
                Semantics(
                  button: true,
                  label: 'Volver',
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
                        enModoEditar ? 'Editar planificación' : 'Planificación diaria',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.label, letterSpacing: -0.3),
                      ),
                      if (subtituloFecha.isNotEmpty)
                        Text(
                          subtituloFecha,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2),
                        ),
                    ],
                  ),
                ),
                if (_puedeVerPanel && !widget.desdePanel && !_cargando)
                  FcToque(
                    alTocar: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => PlanificacionDiariaPanelPantalla(api: widget.api)),
                      );
                    },
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: accentBorder),
                      ),
                      child: Text('Tablero', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: accent)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.error_outline_rounded, size: 42, color: p.red),
                              const SizedBox(height: 10),
                              Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: p.label)),
                              const SizedBox(height: 14),
                              FilledButton(onPressed: _cargarInicio, child: const Text('Reintentar')),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        children: [
                          _seccionResponsable(p, accent, accentSoft),
                          const SizedBox(height: 12),
                          _seccionEquipoYSede(p, accent, accentSoft, accentBorder),
                          const SizedBox(height: 12),
                          _seccionActividades(p, accent, accentSoft, accentBorder, totalTareas, hechas, pct, todoListo),
                          const SizedBox(height: 12),
                          _seccionObservacionYAgenda(p, accent),
                        ],
                      ),
          ),
          if (!_cargando && _error == null)
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
              decoration: BoxDecoration(
                color: p.card,
                border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.35))),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  key: const Key('pdi_btn_guardar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                  onPressed: _guardando ? null : _guardar,
                  child: _guardando
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.3, color: Colors.white))
                      : Text(etiquetaBotonGuardar),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _seccionResponsable(FcPaleta p, Color accent, Color accentSoft) {
    final c = _colaborador;
    if (c != null && aInt(c['id']) > 0) {
      final det = [txt(c, 'ubicacion_nombre'), txt(c, 'cargo')].where((s) => s.isNotEmpty).join(' · ');
      return FcGrupo(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            UbicAvatarUsuario(
              api: widget.api,
              fotoUrl: txt(c, 'foto_url'),
              iniciales: _inicialesDe(txt(c, 'nombre_completo')),
              size: 46,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txt(c, 'nombre_completo'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label),
                  ),
                  Text(
                    det.isEmpty ? 'Responsable de hoy' : det,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FcToque(
              alTocar: () => setState(() => _colaborador = null),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: accentSoft, borderRadius: BorderRadius.circular(999)),
                child: Text('Cambiar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
              ),
            ),
          ],
        ),
      );
    }

    final ordenados = List<Map<String, dynamic>>.from(_colaboradores)
      ..sort((a, b) {
        final d = _puntajeResponsable(b).compareTo(_puntajeResponsable(a));
        return d != 0 ? d : txt(a, 'nombre_completo').compareTo(txt(b, 'nombre_completo'));
      });
    final top = ordenados.take(10).toList();

    return FcGrupo(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('¿Quién realiza la planificación?', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label)),
                    Text('Toca tu nombre para empezar', style: TextStyle(fontSize: 12.5, color: p.label2)),
                  ],
                ),
              ),
              FcToque(
                alTocar: () => _abrirSelectorPersonas(esResponsable: true),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accentSoft, borderRadius: BorderRadius.circular(999)),
                  child: Text('Buscar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: top.length + (ordenados.length > top.length ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                if (i == top.length) {
                  return _TilePersona(
                    api: widget.api,
                    p: p,
                    accent: accent,
                    nombre: 'Todos',
                    sub: '${ordenados.length} personas',
                    esMas: true,
                    iconoMas: Icons.more_horiz_rounded,
                    alTocar: () => _abrirSelectorPersonas(esResponsable: true),
                  );
                }
                final item = top[i];
                final id = aInt(item['id']);
                final esFrec = aInt(item['frecuencia_resp']) > 0 || (_freqRespLocal[id] ?? 0) > 0;
                return _TilePersona(
                  api: widget.api,
                  p: p,
                  accent: accent,
                  nombre: _nombreCorto(item),
                  sub: esFrec ? 'Frecuente' : (txt(item, 'ubicacion_nombre').isNotEmpty ? txt(item, 'ubicacion_nombre') : 'Activo'),
                  fotoUrl: txt(item, 'foto_url'),
                  iniciales: txt(item, 'iniciales').isNotEmpty ? txt(item, 'iniciales') : _inicialesDe(txt(item, 'nombre_completo')),
                  alTocar: () => _seleccionarResponsable(item),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _seccionEquipoYSede(FcPaleta p, Color accent, Color accentSoft, Color accentBorder) {
    final actualId = aInt(_colaborador?['id']);
    final locActual = _locationId ?? aInt(_colaborador?['location_id']);
    final todos = _colaboradores.where((c) => aInt(c['id']) != actualId).toList()
      ..sort((a, b) {
        final d = _puntajeCompanero(b).compareTo(_puntajeCompanero(a));
        return d != 0 ? d : txt(a, 'nombre_completo').compareTo(txt(b, 'nombre_completo'));
      });
    final visibles = todos.take(12).toList();
    final seleccionados = _acompanantesIds
        .map((id) => todos.cast<Map<String, dynamic>?>().firstWhere((c) => aInt(c?['id']) == id, orElse: () => null))
        .whereType<Map<String, dynamic>>()
        .toList();

    return FcGrupo(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Sede', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.label)),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: p.bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.sep.withValues(alpha: 0.35)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: _ubicaciones.any((u) => aInt(u['id']) == _locationId) ? _locationId : null,
                      isExpanded: true,
                      dropdownColor: p.card,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('Sin sede específica')),
                        for (final ub in _ubicaciones)
                          DropdownMenuItem<int?>(
                            value: aInt(ub['id']),
                            child: Text(txt(ub, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _locationId = v;
                          final ubSel = v == null
                              ? null
                              : _ubicaciones.cast<Map<String, dynamic>?>().firstWhere(
                                    (u) => aInt(u?['id']) == v,
                                    orElse: () => null,
                                  );
                          _ubicacionNombre = ubSel == null ? '' : txt(ubSel, 'nombre');
                          _asegurarPlantillaActivaParaSede();
                        });
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Compañeros contigo', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                    Text('Tus más frecuentes primero · toca para sumar', style: TextStyle(fontSize: 12, color: p.label2)),
                  ],
                ),
              ),
              FcToque(
                alTocar: () => _abrirSelectorPersonas(esResponsable: false),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: accentSoft, borderRadius: BorderRadius.circular(999)),
                  child: Text('+ Otro', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent)),
                ),
              ),
            ],
          ),
          if (seleccionados.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in seleccionados)
                  FcToque(
                    alTocar: () => _alternarCompanero(aInt(c['id'])),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
                      decoration: BoxDecoration(
                        color: accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: accentBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UbicAvatarUsuario(
                            api: widget.api,
                            fotoUrl: txt(c, 'foto_url'),
                            iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : _inicialesDe(txt(c, 'nombre_completo')),
                            size: 22,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              txt(c, 'nombre_completo'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: accent),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(Icons.close_rounded, size: 14, color: accent),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: visibles.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                if (i == visibles.length) {
                  return _TilePersona(
                    api: widget.api,
                    p: p,
                    accent: accent,
                    nombre: 'Buscar',
                    sub: 'Otro',
                    esMas: true,
                    iconoMas: Icons.add_rounded,
                    alTocar: () => _abrirSelectorPersonas(esResponsable: false),
                  );
                }
                final c = visibles[i];
                final id = aInt(c['id']);
                final on = _acompanantesIds.contains(id);
                final esFrec = (_freqCompSrv[id] ?? aInt(c['frecuencia_comp'])) > 0 || (_freqCompLocal[id] ?? 0) > 0;
                final sub = esFrec
                    ? 'Frecuente'
                    : ((locActual > 0 && aInt(c['location_id']) == locActual)
                        ? 'Tu sede'
                        : (txt(c, 'ubicacion_nombre').isNotEmpty ? txt(c, 'ubicacion_nombre') : 'Equipo'));
                return _TilePersona(
                  api: widget.api,
                  p: p,
                  accent: accent,
                  nombre: _nombreCorto(c),
                  sub: sub,
                  fotoUrl: txt(c, 'foto_url'),
                  iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : _inicialesDe(txt(c, 'nombre_completo')),
                  seleccionado: on,
                  alTocar: () => _alternarCompanero(id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _seccionActividades(
    FcPaleta p,
    Color accent,
    Color accentSoft,
    Color accentBorder,
    int total,
    int hechas,
    int pct,
    bool todoListo,
  ) {
    final actualesLower = _tareas.map((t) => t.texto.toLowerCase().trim()).toSet();
    final rapidas = _plantillasRapidasParaSede();
    final plActiva = _plantillas.cast<Map<String, dynamic>?>().firstWhere(
              (pl) => aInt(pl?['id']) == _plantillaActivaId,
              orElse: () => null,
            ) ??
        (rapidas.isNotEmpty ? rapidas.first : (_plantillas.isNotEmpty ? _plantillas.first : null));
    final nombreActiva = plActiva != null ? txt(plActiva, 'nombre') : '';
    final fuenteSugeridas = plActiva != null ? tareasDePlantilla(plActiva) : _tareasSugeridas;
    final sugeridasRestantes = fuenteSugeridas.where((s) => !actualesLower.contains(s.toLowerCase().trim())).toList();
    final primeraRapidaNombre = rapidas.isNotEmpty ? txt(rapidas.first, 'nombre') : 'Formato tienda';

    return FcGrupo(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Actividades de hoy', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label))),
              Text(
                '$hechas de $total${total > 0 ? ' · $pct%' : ''}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: todoListo ? p.greenInk : accent,
                  fontFeatures: fcTabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: total > 0 ? (hechas / total).clamp(0.0, 1.0) : 0.0,
              minHeight: 6,
              backgroundColor: p.fill,
              valueColor: AlwaysStoppedAnimation(todoListo ? p.green : accent),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < rapidas.length; i++)
                FcToque(
                  alTocar: () => _usarPlantilla(rapidas[i]),
                  child: Container(
                    key: i == 0 ? const Key('pdi_btn_plantilla') : Key('pdi_btn_plantilla_${aInt(rapidas[i]['id'])}'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: accentSoft,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: aInt(rapidas[i]['id']) == aInt(plActiva?['id']) ? accent : accentBorder,
                        width: aInt(rapidas[i]['id']) == aInt(plActiva?['id']) ? 1.3 : 1.0,
                      ),
                    ),
                    child: Text(
                      '+ ${txt(rapidas[i], 'nombre')}',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: accent),
                    ),
                  ),
                ),
              if (_pendientesAnteriores.isNotEmpty)
                FcToque(
                  alTocar: _traerPendientesAnteriores,
                  child: Container(
                    key: const Key('pdi_btn_pendientes'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: p.orangeSoft,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: p.orange.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      '+ Pendientes anteriores (${_pendientesAnteriores.length})',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.orangeInk),
                    ),
                  ),
                ),
              FcToque(
                alTocar: _abrirPlantillas,
                child: Container(
                  key: const Key('pdi_btn_abrir_plantillas'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.layers_outlined, size: 14.5, color: p.label),
                      const SizedBox(width: 5),
                      Text('Plantillas', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('pdi_inp_tarea'),
                  controller: _nuevaTareaCtrl,
                  maxLength: 180,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (v) {
                    _agregarTareaTexto(v);
                    _nuevaTareaCtrl.clear();
                  },
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.label),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Añadir actividad…',
                    hintStyle: TextStyle(fontSize: 14.5, color: p.label3),
                    filled: true,
                    fillColor: p.bg,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.35))),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.35))),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FcToque(
                alTocar: () {
                  _agregarTareaTexto(_nuevaTareaCtrl.text);
                  _nuevaTareaCtrl.clear();
                },
                child: Container(
                  key: const Key('pdi_btn_anadir_tarea'),
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.label, borderRadius: BorderRadius.circular(12)),
                  child: Text('Añadir', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.bg)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_tareas.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Center(
                child: Text(
                  'Toca + $primeraRapidaNombre o escribe arriba tus actividades de hoy.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: p.label2),
                ),
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _tareas.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: 'Marcar actividad',
                        child: FcToque(
                          alTocar: () {
                            HapticFeedback.selectionClick();
                            setState(() => _tareas[i].hecho = !_tareas[i].hecho);
                          },
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                curve: Curves.easeOutCubic,
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _tareas[i].hecho ? p.green : Colors.transparent,
                                  border: Border.all(
                                    color: _tareas[i].hecho ? p.green : p.label3,
                                    width: 2,
                                  ),
                                ),
                                child: _tareas[i].hecho ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_editandoTareaId == _tareas[i].id) ...[
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: TextField(
                              key: Key('pdi_inp_editar_tarea_$i'),
                              controller: _editarTareaCtrl,
                              focusNode: _editarTareaFocus,
                              maxLength: 180,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _confirmarEdicionTareaActiva(),
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.label),
                              decoration: InputDecoration(
                                counterText: '',
                                isDense: true,
                                filled: true,
                                fillColor: p.bg,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: accent, width: 1.4),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: accent, width: 1.4),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: accent, width: 1.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: 'Confirmar edición de actividad',
                          child: FcToque(
                            alTocar: () => _confirmarEdicionTareaActiva(),
                            child: Container(
                              key: Key('pdi_btn_listo_tarea_$i'),
                              height: 36,
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Listo',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ] else ...[
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _tareas[i].hecho = !_tareas[i].hecho);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                _tareas[i].texto,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: _tareas[i].hecho ? p.label2 : p.label,
                                  decoration: _tareas[i].hecho ? TextDecoration.lineThrough : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Editar actividad',
                          child: FcToque(
                            alTocar: () => _iniciarEdicionTarea(_tareas[i]),
                            child: SizedBox(
                              key: Key('pdi_btn_editar_tarea_$i'),
                              width: 40,
                              height: 40,
                              child: Icon(Icons.edit_outlined, size: 17.5, color: p.label2),
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Eliminar actividad',
                          child: FcToque(
                            alTocar: () => setState(() {
                              if (_editandoTareaId == _tareas[i].id) {
                                _editandoTareaId = null;
                              }
                              _tareas.removeAt(i);
                            }),
                            child: SizedBox(
                              key: Key('pdi_btn_quitar_tarea_$i'),
                              width: 40,
                              height: 40,
                              child: Icon(Icons.close_rounded, size: 18, color: p.label3),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          if (sugeridasRestantes.isNotEmpty || _tareas.length >= 2) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  sugeridasRestantes.isNotEmpty
                      ? (nombreActiva.isNotEmpty ? 'Sugerencias · $nombreActiva' : 'Sugerencias rápidas')
                      : 'Formato reutilizable',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label2),
                ),
                if (_tareas.length >= 2)
                  FcToque(
                    alTocar: () => _abrirPlantillas(
                      editorInicial: PlantillaBorradorInicial(
                        tareas: _tareas.map((t) => t.texto).toList(),
                        esCompartida: false,
                      ),
                    ),
                    child: Container(
                      key: const Key('pdi_btn_guardar_como_plantilla'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: accentBorder),
                      ),
                      child: Text(
                        '+ Guardar lista como plantilla',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: accent),
                      ),
                    ),
                  ),
              ],
            ),
            if (sugeridasRestantes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in sugeridasRestantes)
                    FcToque(
                      alTocar: () => _agregarTareaTexto(s),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.sep.withValues(alpha: 0.35)),
                        ),
                        child: Text('+ $s', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label)),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _seccionObservacionYAgenda(FcPaleta p, Color accent) {
    return FcGrupo(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Observación', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
          const SizedBox(height: 8),
          TextField(
            controller: _obsCtrl,
            minLines: 2,
            maxLines: 4,
            maxLength: 1500,
            style: TextStyle(fontSize: 14.5, color: p.label),
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Nota opcional del día…',
              hintStyle: TextStyle(fontSize: 14, color: p.label3),
              filled: true,
              fillColor: p.bg,
              contentPadding: const EdgeInsets.all(12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.35))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.35))),
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeTrackColor: accent,
            title: Text('Llevar a Mi agenda', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
            subtitle: Text('Tacha tus actividades desde la agenda o desde aquí', style: TextStyle(fontSize: 12, color: p.label2)),
            value: _agregarAgenda,
            onChanged: (v) => setState(() => _agregarAgenda = v),
          ),
          if (_planHoyId > 0) ...[
            Divider(height: 1, color: p.sep.withValues(alpha: 0.25)),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: accent,
              title: Text('Enviar nuevo aviso al grupo', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
              subtitle: Text('Además de actualizar la ficha publicada hoy', style: TextStyle(fontSize: 12, color: p.label2)),
              value: _reenviarFicha,
              onChanged: (v) => setState(() => _reenviarFicha = v),
            ),
          ],
        ],
      ),
    );
  }
}

class _TilePersona extends StatelessWidget {
  const _TilePersona({
    required this.api,
    required this.p,
    required this.accent,
    required this.nombre,
    required this.sub,
    required this.alTocar,
    this.fotoUrl = '',
    this.iniciales = 'C',
    this.seleccionado = false,
    this.esMas = false,
    this.iconoMas,
  });

  final Api api;
  final FcPaleta p;
  final Color accent;
  final String nombre;
  final String sub;
  final VoidCallback alTocar;
  final String fotoUrl;
  final String iniciales;
  final bool seleccionado;
  final bool esMas;
  final IconData? iconoMas;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: alTocar,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: seleccionado ? accent : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                  child: esMas
                      ? Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                          child: Icon(iconoMas ?? Icons.add_rounded, color: p.label2, size: 22),
                        )
                      : UbicAvatarUsuario(
                          api: api,
                          fotoUrl: fotoUrl,
                          iniciales: iniciales,
                          size: 48,
                        ),
                ),
                if (seleccionado)
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.card, width: 2),
                      ),
                      child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: seleccionado ? accent : p.label),
            ),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: p.label2),
            ),
          ],
        ),
      ),
    );
  }
}

class _HojaPersonasPlan extends StatefulWidget {
  const _HojaPersonasPlan({
    required this.api,
    required this.esResponsable,
    required this.colaboradores,
    required this.actualId,
    required this.seleccionados,
    required this.puntaje,
    required this.esFrecuente,
    required this.alElegirResponsable,
    required this.alAlternarCompanero,
  });

  final Api api;
  final bool esResponsable;
  final List<Map<String, dynamic>> colaboradores;
  final int actualId;
  final List<int> seleccionados;
  final int Function(Map<String, dynamic>) puntaje;
  final bool Function(Map<String, dynamic>) esFrecuente;
  final ValueChanged<Map<String, dynamic>> alElegirResponsable;
  final ValueChanged<int> alAlternarCompanero;

  @override
  State<_HojaPersonasPlan> createState() => _HojaPersonasPlanState();
}

class _HojaPersonasPlanState extends State<_HojaPersonasPlan> {
  final _buscCtrl = TextEditingController();

  @override
  void dispose() {
    _buscCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final accent = _pdiAccent(p);
    final accentSoft = _pdiAccentSoft(p);
    final q = ubicNormalizar(_buscCtrl.text);

    final lista = widget.colaboradores.where((c) {
      if (!widget.esResponsable && aInt(c['id']) == widget.actualId) return false;
      if (q.isEmpty) return true;
      final bolsa = ubicNormalizar('${txt(c, 'nombre_completo')} ${txt(c, 'cargo')} ${txt(c, 'ubicacion_nombre')}');
      return bolsa.contains(q);
    }).toList()
      ..sort((a, b) {
        final d = widget.puntaje(b).compareTo(widget.puntaje(a));
        return d != 0 ? d : txt(a, 'nombre_completo').compareTo(txt(b, 'nombre_completo'));
      });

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
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.esResponsable ? '¿Quién realiza la planificación?' : 'Agregar compañeros',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label),
                    ),
                  ),
                  FcToque(
                    alTocar: () => Navigator.of(context).pop(),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: p.label, borderRadius: BorderRadius.circular(999)),
                      child: Text(widget.esResponsable ? 'Cerrar' : 'Listo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.bg)),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _buscCtrl,
                onChanged: (_) => setState(() {}),
                style: TextStyle(fontSize: 15, color: p.label),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre o sede…',
                  hintStyle: TextStyle(color: p.label3),
                  prefixIcon: Icon(Icons.search_rounded, size: 19, color: p.label2),
                  filled: true,
                  fillColor: p.bg,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: lista.isEmpty
                  ? Center(child: Text('No se encontraron colaboradores.', style: TextStyle(color: p.label2)))
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(12, 4, 12, MediaQuery.paddingOf(context).bottom + 16),
                      itemCount: lista.length,
                      itemBuilder: (_, i) {
                        final c = lista[i];
                        final cid = aInt(c['id']);
                        final isOn = widget.esResponsable ? widget.actualId == cid : widget.seleccionados.contains(cid);
                        final sub = [
                          if (widget.esFrecuente(c)) '★ Frecuente',
                          txt(c, 'ubicacion_nombre'),
                          txt(c, 'cargo'),
                        ].where((s) => s.isNotEmpty).join(' · ');

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: FcToque(
                            alTocar: () {
                              if (widget.esResponsable) {
                                widget.alElegirResponsable(c);
                              } else {
                                widget.alAlternarCompanero(cid);
                                setState(() {});
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: isOn ? accentSoft : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  UbicAvatarUsuario(
                                    api: widget.api,
                                    fotoUrl: txt(c, 'foto_url'),
                                    iniciales: txt(c, 'iniciales').isNotEmpty ? txt(c, 'iniciales') : _inicialesDe(txt(c, 'nombre_completo')),
                                    size: 40,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(txt(c, 'nombre_completo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
                                        Text(sub.isEmpty ? 'Colaborador' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isOn ? accent : Colors.transparent,
                                      border: isOn ? null : Border.all(color: p.label3, width: 1.8),
                                    ),
                                    child: isOn ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

String _inicialesDe(String nombre) {
  final partes = nombre.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).take(2).toList();
  if (partes.isEmpty) return 'C';
  return partes.map((p) => p[0].toUpperCase()).join();
}

String _nombreCorto(Map<String, dynamic> c) {
  final corto = txt(c, 'nombre_corto');
  if (corto.isNotEmpty) return corto;
  final partes = txt(c, 'nombre_completo').trim().split(RegExp(r'\s+'));
  return partes.isNotEmpty && partes.first.isNotEmpty ? partes.first : 'Colaborador';
}
