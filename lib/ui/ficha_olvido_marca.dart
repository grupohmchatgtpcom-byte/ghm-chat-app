import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/asistencias.dart';
import 'apariencia.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

const _marcasOrdenCard = <({String clave, String nombre})>[
  (clave: 'entrada', nombre: 'Entrada'),
  (clave: 'salida', nombre: 'Salida'),
  (clave: 'reingreso', nombre: 'Reingreso'),
  (clave: 'salida_final', nombre: 'Salida final'),
];

String _nombreMarcaPorClave(String clave) => switch (clave) {
      'entrada' => 'Entrada',
      'salida' => 'Salida',
      'reingreso' => 'Reingreso',
      'salida_final' => 'Salida final',
      _ => clave.isEmpty ? 'Marca' : clave,
    };

String _formatearHhmm12Card(String hhmm) {
  final p = hhmm.trim().split(':');
  if (p.length < 2) return hhmm;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return hhmm;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final suf = h >= 12 ? 'p. m.' : 'a. m.';
  return '$h12:${m.toString().padLeft(2, '0')} $suf';
}

/// Hidratador en lote (`/olvido-marca/estado-lote?ids=1,2,3`, equivalente a `public/chat-olvido-marca.js`)
/// que mantiene el estado vivo de las tarjetas y los permisos de gestión de RRHH.
class ColaEstadoOlvidoMarca {
  ColaEstadoOlvidoMarca(this.api);

  final Api api;
  final Set<int> _cola = {};
  final Map<int, Map<String, dynamic>> _snapshots = {};
  final Set<VoidCallback> _oyentes = {};

  bool puedeGestionar = false;
  Map<String, dynamic> permisos = const {};
  int? miColaboradorId;
  Timer? _timer;

  static final Expando<ColaEstadoOlvidoMarca> _porApi = Expando<ColaEstadoOlvidoMarca>('cola_estado_olvido_marca');

  static ColaEstadoOlvidoMarca de(Api api) {
    var inst = _porApi[api];
    if (inst == null) {
      inst = ColaEstadoOlvidoMarca(api);
      _porApi[api] = inst;
    }
    return inst;
  }

  Map<String, dynamic>? snapshotDe(int id) => _snapshots[id];

  void guardarSnapshot(int id, Map<String, dynamic> snap) {
    if (id <= 0 || snap.isEmpty) return;
    _snapshots[id] = snap;
    for (final fn in List<VoidCallback>.of(_oyentes)) {
      fn();
    }
  }

  void suscribir(int id, VoidCallback oyente) {
    _oyentes.add(oyente);
    if (id > 0) {
      _encolar(id);
    }
  }

  void refrescar(int id) {
    if (id > 0) {
      _encolar(id);
    }
  }

  void _encolar(int id) {
    _cola.add(id);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 120), _despachar);
  }

  void desuscribir(VoidCallback oyente) {
    _oyentes.remove(oyente);
  }

  Future<void> _despachar() async {
    if (_cola.isEmpty) return;
    final ids = (_cola.toList()..sort()).take(50).toList();
    _cola.removeAll(ids);
    try {
      final r = await api.get('/olvido-marca/estado-lote', query: {'ids': ids.join(',')});
      if (!aBool(r['ok'])) return;
      puedeGestionar = aBool(r['puede_gestionar']);
      permisos = aMapa(r['permisos']);
      final rawColab = r['mi_colaborador_id'];
      miColaboradorId = rawColab == null ? null : (aInt(rawColab) > 0 ? aInt(rawColab) : null);

      final items = aMapa(r['items']);
      for (final e in items.entries) {
        final k = int.tryParse(e.key) ?? 0;
        if (k > 0 && e.value is Map) {
          _snapshots[k] = aMapa(e.value);
        }
      }
      for (final fn in List<VoidCallback>.of(_oyentes)) {
        fn();
      }
    } catch (_) {}
  }
}

/// Tarjeta interactiva en el chat para `entidad_tipo == 'olvido_marca'`
/// («Reportar marca / olvido» · RRHH / Asistencia).
class TarjetaOlvidoMarca extends StatefulWidget {
  const TarjetaOlvidoMarca({
    super.key,
    required this.ficha,
    required this.c,
  });

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaOlvidoMarca> createState() => _TarjetaOlvidoMarcaState();
}

class _TarjetaOlvidoMarcaState extends State<TarjetaOlvidoMarca> {
  late ColaEstadoOlvidoMarca _sinc;
  String? _horaElegida;
  String? _marcaTipoElegido;
  bool _procesando = false;

  int get _id {
    final sId = aInt(widget.ficha.snapshot['id']);
    return sId > 0 ? sId : widget.ficha.entidadId;
  }

  Map<String, dynamic> get _snap => _sinc.snapshotDe(_id) ?? widget.ficha.snapshot;

  @override
  void initState() {
    super.initState();
    _sinc = ColaEstadoOlvidoMarca.de(widget.c.api);
    _sinc.suscribir(_id, _alSincronizar);
  }

  @override
  void didUpdateWidget(covariant TarjetaOlvidoMarca old) {
    super.didUpdateWidget(old);
    if (old.c.api != widget.c.api || old.ficha.entidadId != widget.ficha.entidadId) {
      _sinc.desuscribir(_alSincronizar);
      _sinc = ColaEstadoOlvidoMarca.de(widget.c.api);
      _horaElegida = null;
      _marcaTipoElegido = null;
      _sinc.suscribir(_id, _alSincronizar);
    }
  }

  @override
  void dispose() {
    _sinc.desuscribir(_alSincronizar);
    super.dispose();
  }

  void _alSincronizar() {
    if (mounted) setState(() {});
  }

  String _marcaTipoEfectivo(Map<String, dynamic> s) {
    if (_marcaTipoElegido != null && _marcaTipoElegido!.isNotEmpty) return _marcaTipoElegido!;
    final mt = aTexto(s['marca_tipo']).trim();
    if (mt.isNotEmpty) return mt;
    return aTexto(s['tipo_reporte']) == 'sin_asistencia' ? 'entrada' : 'salida';
  }

  String _horaEfectiva(Map<String, dynamic> s, String marcaTipo) {
    if (_horaElegida != null && _horaElegida!.isNotEmpty) return _horaElegida!;
    final hr = aTexto(s['hora_reportada']).trim();
    if (hr.isNotEmpty) return hr;
    return switch (marcaTipo) {
      'entrada' => '08:00',
      'reingreso' => '13:30',
      _ => '17:30',
    };
  }

  Future<void> _cambiarHora(Map<String, dynamic> s) async {
    final marca = _marcaTipoEfectivo(s);
    final actual = _horaEfectiva(s, marca);
    final p = actual.split(':');
    final hIni = p.length >= 2 ? (int.tryParse(p[0]) ?? 17) : 17;
    final mIni = p.length >= 2 ? (int.tryParse(p[1]) ?? 30) : 30;

    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hIni.clamp(0, 23), minute: mIni.clamp(0, 59)),
      helpText: 'Hora para registrar ${_nombreMarcaPorClave(marca)}',
      cancelText: 'Cancelar',
      confirmText: 'Usar hora',
    );
    if (elegida == null || !mounted) return;
    final hh = elegida.hour.toString().padLeft(2, '0');
    final mm = elegida.minute.toString().padLeft(2, '0');
    setState(() {
      _horaElegida = '$hh:$mm';
    });
  }

  Future<String?> _pedirNotaDialogo({
    required String titulo,
    required String subtitulo,
    required String etiquetaBoton,
    required Color colorBoton,
  }) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: pal.tarjeta,
        title: Text(titulo, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(subtitulo, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              minLines: 2,
              maxLines: 4,
              maxLength: 240,
              autofocus: true,
              style: TextStyle(fontSize: 14, color: pal.tinta),
              decoration: InputDecoration(
                hintText: 'Nota opcional...',
                hintStyle: TextStyle(color: pal.gris2, fontSize: 13),
                filled: true,
                fillColor: pal.superficie,
                contentPadding: const EdgeInsets.all(11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(11),
                  borderSide: BorderSide(color: pal.borde),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(null),
            child: Text('Cancelar', style: TextStyle(color: pal.gris)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colorBoton),
            onPressed: () => Navigator.of(dCtx).pop(ctrl.text.trim()),
            child: Text(etiquetaBoton),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return res;
  }

  Future<void> _ejecutarAccion(String accion) async {
    if (_procesando) return;
    final id = _id;
    if (id <= 0) return;

    final s = _snap;
    final marcaTipo = _marcaTipoEfectivo(s);
    final hora = _horaEfectiva(s, marcaTipo);
    var nota = '';

    if (accion == 'aprobar_marca') {
      if (hora.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Indica la hora para registrar la marca.')),
        );
        return;
      }
    } else if (accion == 'justificar') {
      final n = await _pedirNotaDialogo(
        titulo: '📋 Justificar día',
        subtitulo: 'Puedes escribir una nota opcional o dejarla vacía para usar el motivo del colaborador.',
        etiquetaBoton: 'Justificar día',
        colorBoton: const Color(0xFF2563EB),
      );
      if (n == null || !mounted) return;
      nota = n;
    } else if (accion == 'rechazar') {
      final n = await _pedirNotaDialogo(
        titulo: '❌ Rechazar reporte',
        subtitulo: 'Indica el motivo del rechazo (opcional):',
        etiquetaBoton: 'Rechazar',
        colorBoton: const Color(0xFFDC2626),
      );
      if (n == null || !mounted) return;
      nota = n;
    }

    setState(() => _procesando = true);
    final mensajero = ScaffoldMessenger.of(context);

    try {
      final r = await widget.c.api.postJson('/olvido-marca/$id/accion', {
        'accion': accion,
        'marca_tipo': accion == 'aprobar_marca' ? marcaTipo : '',
        'hora': accion == 'aprobar_marca' ? hora : '',
        'nota': nota,
      });
      if (!mounted) return;
      setState(() => _procesando = false);

      if (!aBool(r['ok'])) {
        mensajero.showSnackBar(
          SnackBar(content: Text(aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo ejecutar la acción.')),
        );
        return;
      }

      if (r['snapshot'] is Map) {
        _sinc.guardarSnapshot(id, aMapa(r['snapshot']));
      } else {
        _sinc.refrescar(id);
      }
      widget.c.alCambiar?.call();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _procesando = false);
      if (e.status == 409) {
        _sinc.refrescar(id);
      }
      mensajero.showSnackBar(
        SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}.' : e.mensaje)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _procesando = false);
      mensajero.showSnackBar(
        const SnackBar(content: Text('Error al procesar la acción.')),
      );
    }
  }

  Future<void> _verEnAsistencias(Map<String, dynamic> s) async {
    final fecha = aTexto(s['fecha']).trim();
    final colabId = aInt(s['colaborador_id']);
    await abrirAsistencias(
      context,
      widget.c.api,
      fecha: fecha,
      persona: colabId,
    );
    if (mounted && _id > 0) {
      _sinc.refrescar(_id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final id = _id;
    final est = aTexto(s['estado']).isNotEmpty ? aTexto(s['estado']) : 'pendiente';
    final folio = aTexto(s['folio']).isNotEmpty ? aTexto(s['folio']) : (id > 0 ? 'RM-${'$id'.padLeft(4, '0')}' : 'RM');
    final fecha = aTexto(s['fecha']).trim();
    final fechaTexto = aTexto(s['fecha_texto']).isNotEmpty ? aTexto(s['fecha_texto']) : fecha;
    final colabId = aInt(s['colaborador_id']);
    final colabNombre = aTexto(s['colaborador_nombre']).isNotEmpty ? aTexto(s['colaborador_nombre']) : 'Colaborador';
    final subPartes = [
      if (aTexto(s['colaborador_cargo']).trim().isNotEmpty) aTexto(s['colaborador_cargo']).trim(),
      if (aTexto(s['colaborador_empresa']).trim().isNotEmpty) aTexto(s['colaborador_empresa']).trim(),
    ];
    final colabSub = subPartes.join(' · ');

    final tipoEtiqueta = aTexto(s['tipo_etiqueta']).isNotEmpty ? aTexto(s['tipo_etiqueta']) : 'Reporte de marca';
    final horaReportadaTxt = aTexto(s['hora_reportada_txt']).trim();
    final motivo = aTexto(s['motivo']).trim();
    final marcas = aMapa(s['marcas']);
    final creadoEn = aTexto(s['creado_en']).trim();

    final (coloresHeader, kickerHeader) = switch (est) {
      'aprobado' => (const [Color(0xFF16A34A), Color(0xFF15803D)], 'MARCA REGISTRADA'),
      'justificado' => (const [Color(0xFF2563EB), Color(0xFF1D4ED8)], 'DÍA JUSTIFICADO'),
      'rechazado' => (const [Color(0xFFDC2626), Color(0xFFB91C1C)], 'REPORTE RECHAZADO'),
      _ => (const [Color(0xFFD97706), Color(0xFFB45309)], 'REPORTE DE MARCA · PENDIENTE'),
    };

    final puedeGestionar = _sinc.puedeGestionar;
    final miColab = _sinc.miColaboradorId;
    final esPropio = miColab != null && miColab > 0 && colabId > 0 && miColab == colabId;
    final mostrarAcciones = est == 'pendiente' && puedeGestionar && !esPropio && id > 0;

    final pDet = _sinc.permisos;
    final puedeRegistrarMarca = aBool(pDet['registrar_manual']) || aBool(pDet['corregir']) || aBool(pDet['editar']);
    final sinEntrada = aTexto(aMapa(marcas['entrada'])['hora']).trim().isEmpty;
    final puedeJustificar = sinEntrada && aBool(pDet['ausencias']);

    final marcaTipo = _marcaTipoEfectivo(s);
    final marcaLbl = (aTexto(s['marca_tipo']).trim().isNotEmpty && _marcaTipoElegido == null && aTexto(s['marca_nombre']).trim().isNotEmpty)
        ? aTexto(s['marca_nombre']).trim()
        : _nombreMarcaPorClave(marcaTipo);
    final horaSel = _horaEfectiva(s, marcaTipo);
    final permiteCambiarMarcaEnCard = aTexto(s['marca_tipo']).trim().isEmpty;

    return Container(
      key: ValueKey('ficha_olvido_marca_${cKey(widget.c.mensajeId, id)}'),
      constraints: const BoxConstraints(maxWidth: 412),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Cabecera con gradiente por estado
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: coloresHeader,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kickerHeader,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        fechaTexto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    folio,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Cuerpo de la tarjeta
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Colaborador
                Row(
                  children: [
                    _AvatarColaboradorOlvido(
                      api: widget.c.api,
                      colaboradorId: colabId,
                      nombre: colabNombre,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            colabNombre,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
                          ),
                          if (colabSub.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                colabSub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: pal.gris),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: pal.borde),
                const SizedBox(height: 8),

                // Franja del tipo de reporte + hora reportada
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.claro(const Color(0xFFFFFBEB)),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        '🕒 $tipoEtiqueta',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(const Color(0xFF92400E)),
                        ),
                      ),
                      if (horaReportadaTxt.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: pal.claro(const Color(0xFFFEF3C7)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Hora: $horaReportadaTxt',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: pal.oscuro(const Color(0xFFB45309)),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Grilla 2x2 de las 4 marcas del día
                _MarcasDelDiaCard(marcas: marcas),

                // Motivo explicado por el colaborador
                if (motivo.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(9),
                        bottomRight: Radius.circular(9),
                      ),
                      border: const Border(
                        left: BorderSide(color: Color(0xFFD97706), width: 3),
                      ),
                    ),
                    child: Text(
                      '“$motivo”',
                      style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.4),
                    ),
                  ),
                ],

                // Bloque de resolución cuando ya no está pendiente
                if (est != 'pendiente') ...[
                  const SizedBox(height: 8),
                  _BloqueResolucionOlvido(snap: s, estado: est),
                ],

                // Controles interactivos para RRHH cuando está pendiente y no es su propio reporte
                if (mostrarAcciones) ...[
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: pal.borde),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (puedeRegistrarMarca) ...[
                          if (permiteCambiarMarcaEnCard) ...[
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final m in _marcasOrdenCard) ...[
                                    Padding(
                                      padding: const EdgeInsets.only(right: 5),
                                      child: ChoiceChip(
                                        selected: marcaTipo == m.clave,
                                        selectedColor: pal.claro(const Color(0xFFFEF3C7)),
                                        backgroundColor: pal.tarjeta,
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          m.nombre,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: marcaTipo == m.clave
                                                ? pal.oscuro(const Color(0xFF92400E))
                                                : pal.gris,
                                          ),
                                        ),
                                        onSelected: _procesando
                                            ? null
                                            : (_) => setState(() => _marcaTipoElegido = m.clave),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          Row(
                            children: [
                              Text(
                                'Hora $marcaLbl:',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: InkWell(
                                  key: ValueKey('ficha_olvido_marca_hora_$id'),
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _procesando ? null : () => _cambiarHora(s),
                                  child: Container(
                                    height: 34,
                                    padding: const EdgeInsets.symmetric(horizontal: 9),
                                    decoration: BoxDecoration(
                                      color: pal.tarjeta,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: pal.borde),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.schedule_rounded, size: 15, color: Color(0xFFD97706)),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '${_formatearHhmm12Card(horaSel)} ($horaSel)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: pal.tinta,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                        Icon(Icons.edit_rounded, size: 13, color: pal.gris),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          _BotonAccionOlvido(
                            key: ValueKey('ficha_olvido_marca_aprobar_$id'),
                            texto: _procesando ? 'Procesando...' : '✅ Registrar $marcaLbl',
                            fondo: const Color(0xFF16A34A),
                            letra: Colors.white,
                            habilitado: !_procesando,
                            onTap: () => _ejecutarAccion('aprobar_marca'),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Row(
                          children: [
                            if (puedeJustificar) ...[
                              Expanded(
                                child: _BotonAccionOlvido(
                                  key: ValueKey('ficha_olvido_marca_justificar_$id'),
                                  texto: '📋 Justificar día',
                                  fondo: const Color(0xFF2563EB),
                                  letra: Colors.white,
                                  habilitado: !_procesando,
                                  onTap: () => _ejecutarAccion('justificar'),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: _BotonAccionOlvido(
                                key: ValueKey('ficha_olvido_marca_rechazar_$id'),
                                texto: '❌ Rechazar',
                                fondo: pal.claro(const Color(0xFFFEE2E2)),
                                letra: pal.oscuro(const Color(0xFFB91C1C)),
                                habilitado: !_procesando,
                                onTap: () => _ejecutarAccion('rechazar'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // Botón para RRHH: Ver día en Asistencias
                if (puedeGestionar && fecha.isNotEmpty && colabId > 0) ...[
                  const SizedBox(height: 8),
                  _BotonAccionOlvido(
                    key: ValueKey('ficha_olvido_marca_ver_asistencias_$id'),
                    texto: '👁️ Ver día en Asistencias',
                    fondo: pal.superficie,
                    letra: pal.tinta,
                    borde: pal.borde,
                    habilitado: !_procesando,
                    onTap: () => _verEnAsistencias(s),
                  ),
                ],

                // Pie de tarjeta
                const SizedBox(height: 8),
                Divider(height: 1, color: pal.borde),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Ventana máx. 36h', style: TextStyle(fontSize: 11, color: pal.gris)),
                    if (creadoEn.isNotEmpty)
                      Flexible(
                        child: Text(
                          creadoEn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

int cKey(int mensajeId, int entidadId) => mensajeId > 0 ? mensajeId : entidadId;

class _AvatarColaboradorOlvido extends StatelessWidget {
  const _AvatarColaboradorOlvido({
    required this.api,
    required this.colaboradorId,
    required this.nombre,
  });

  final Api api;
  final int colaboradorId;
  final String nombre;

  String get _iniciales {
    final partes = nombre.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    final a = partes.first.characters.first;
    final b = partes.length > 1 ? partes[1].characters.first : '';
    return '$a$b'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFEF3C7)),
        shape: BoxShape.circle,
      ),
      child: Text(
        _iniciales,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: pal.oscuro(const Color(0xFFB45309)),
        ),
      ),
    );

    if (colaboradorId <= 0) return fallback;

    return ClipOval(
      child: SizedBox(
        width: 36,
        height: 36,
        child: Image.network(
          '$apiBase/colaboradores/$colaboradorId/avatar',
          headers: api.cabeceras,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }
}

class _MarcasDelDiaCard extends StatelessWidget {
  const _MarcasDelDiaCard({required this.marcas});

  final Map<String, dynamic> marcas;

  @override
  Widget build(BuildContext context) {
    Widget celda(({String clave, String nombre}) def) {
      final mk = aMapa(marcas[def.clave]);
      final nombre = aTexto(mk['nombre']).isNotEmpty ? aTexto(mk['nombre']) : def.nombre;
      final hora = aTexto(mk['hora']).trim();
      final tiene = hora.isNotEmpty;

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: pal.superficie,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: pal.borde),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: pal.gris),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              tiene ? hora : 'Sin marcar',
              style: TextStyle(
                fontSize: tiene ? 11.5 : 10.5,
                fontWeight: FontWeight.w800,
                color: tiene
                    ? pal.oscuro(const Color(0xFF15803D))
                    : pal.oscuro(const Color(0xFFB45309)),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: celda(_marcasOrdenCard[0])),
            const SizedBox(width: 5),
            Expanded(child: celda(_marcasOrdenCard[1])),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(child: celda(_marcasOrdenCard[2])),
            const SizedBox(width: 5),
            Expanded(child: celda(_marcasOrdenCard[3])),
          ],
        ),
      ],
    );
  }
}

class _BloqueResolucionOlvido extends StatelessWidget {
  const _BloqueResolucionOlvido({
    required this.snap,
    required this.estado,
  });

  final Map<String, dynamic> snap;
  final String estado;

  @override
  Widget build(BuildContext context) {
    final resueltoPor = aTexto(snap['resuelto_por']).isNotEmpty ? aTexto(snap['resuelto_por']) : 'RRHH';
    final horaAplicada = aTexto(snap['hora_aplicada_txt']).trim();
    final marcaNombre = aTexto(snap['marca_nombre']).isNotEmpty
        ? aTexto(snap['marca_nombre'])
        : _nombreMarcaPorClave(aTexto(snap['marca_tipo']));
    final notaRes = aTexto(snap['nota_resolucion']).trim();
    final resueltoEn = aTexto(snap['resuelto_en']).trim();

    final (fondo, letra, titulo) = switch (estado) {
      'aprobado' => (
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D),
          '✅ Aprobado por $resueltoPor${horaAplicada.isNotEmpty ? ' · $marcaNombre $horaAplicada' : ''}',
        ),
      'justificado' => (
          const Color(0xFFDBEAFE),
          const Color(0xFF1D4ED8),
          '📋 Día justificado por $resueltoPor',
        ),
      _ => (
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C),
          '❌ Rechazado por $resueltoPor',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.claro(fondo),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(letra), height: 1.3),
          ),
          if (notaRes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                notaRes,
                style: TextStyle(fontSize: 12, color: pal.oscuro(letra), height: 1.35),
              ),
            ),
          if (resueltoEn.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                resueltoEn,
                style: TextStyle(
                  fontSize: 11,
                  color: pal.oscuro(letra).withValues(alpha: 0.85),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BotonAccionOlvido extends StatelessWidget {
  const _BotonAccionOlvido({
    super.key,
    required this.texto,
    required this.fondo,
    required this.letra,
    this.borde,
    required this.habilitado,
    required this.onTap,
  });

  final String texto;
  final Color fondo;
  final Color letra;
  final Color? borde;
  final bool habilitado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: habilitado ? 1 : 0.55,
      child: Material(
        color: fondo,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: habilitado ? onTap : null,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: borde != null ? Border.all(color: borde!) : null,
            ),
            child: Text(
              texto,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra),
            ),
          ),
        ),
      ),
    );
  }
}
