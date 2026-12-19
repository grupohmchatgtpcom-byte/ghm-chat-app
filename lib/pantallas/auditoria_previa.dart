import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../api/auditoria_previa.dart';
import '../modelos/auditoria_previa.dart';
import '../ui/apariencia.dart';
import '../ui/auditoria_previa_ui.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, avisoCorto;
import '../ui/selector_buscable.dart';
import '../ui/tema.dart';
import 'visor_imagenes.dart';

/// Pantalla independiente de «Auditoría previa» (p. ej. al abrir un caso desde el menú del chat).
class AuditoriaPreviaPantalla extends StatelessWidget {
  const AuditoriaPreviaPantalla({
    super.key,
    required this.api,
    this.auditoriaInicialId,
  });

  final Api api;
  final int? auditoriaInicialId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        title: const Text('Auditoría previa'),
      ),
      body: AuditoriaPreviaVista(
        api: api,
        auditoriaInicialId: auditoriaInicialId,
      ),
    );
  }
}

/// Vista reutilizable de «Auditoría previa»: se incrusta como pestaña en `ObservacionesJiraVista`
/// y también en `AuditoriaPreviaPantalla`.
class AuditoriaPreviaVista extends StatefulWidget {
  const AuditoriaPreviaVista({
    super.key,
    required this.api,
    this.auditoriaInicialId,
    this.datosIniciales,
  });

  final Api api;
  final int? auditoriaInicialId;
  final AuditoriaPreviaDatos? datosIniciales;

  @override
  State<AuditoriaPreviaVista> createState() => _AuditoriaPreviaVistaState();
}

class _AuditoriaPreviaVistaState extends State<AuditoriaPreviaVista> {
  late final AuditoriaPreviaApi _audApi = AuditoriaPreviaApi(widget.api);
  final _buscar = TextEditingController();

  AuditoriaPreviaDatos? _datos;
  bool _cargando = true;
  String? _error;
  String _filtro = 'pendientes'; // pendientes | para_mi | con_solucion | aprobadas | todas
  int? _ocupadoId;

  @override
  void initState() {
    super.initState();
    if (widget.datosIniciales != null) {
      _datos = widget.datosIniciales;
      _cargando = false;
    } else {
      _cargar();
    }
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final d = await _audApi.datos();
      if (!mounted) return;
      setState(() {
        _datos = d;
        _cargando = false;
        if (widget.auditoriaInicialId != null &&
            d.items.any((x) => x.id == widget.auditoriaInicialId && x.aprobada)) {
          _filtro = 'todas';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _cargando = false;
      });
    }
  }

  List<AuditoriaPreviaItem> _filtrados(AuditoriaPreviaDatos d) {
    final q = _buscar.text.trim().toLowerCase();
    return d.items.where((it) {
      if (_filtro == 'pendientes' && !it.enAuditoria) return false;
      if (_filtro == 'para_mi' && !(it.enAuditoria && it.esParaMi)) return false;
      if (_filtro == 'con_solucion' && !(it.enAuditoria && it.tieneSolucion)) return false;
      if (_filtro == 'aprobadas' && !it.aprobada) return false;
      if (q.isNotEmpty) {
        final hay = '${it.id} ${it.titulo} ${it.motivo} ${it.tipoLabel} ${it.conversacionNombre} '
                '${d.nombreDe(it.enviadoPor)} ${d.nombreDe(it.asignadoUserId)} ${it.asignadoSeccionNombre} '
                '${it.solucionNota}'
            .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _asignar(AuditoriaPreviaItem it, AuditoriaPreviaDatos d) async {
    String tipo = it.asignadoUserId != null
        ? 'persona'
        : (it.asignadoSeccionId != null ? 'departamento' : 'persona');
    int? userId = it.asignadoUserId;
    int? seccionId = it.asignadoSeccionId;
    final notaCtrl = TextEditingController();
    String? err;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.fondo,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Asignar Auditoría #${it.id}',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.texto)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Persona'),
                      selected: tipo == 'persona',
                      onSelected: (_) => setM(() {
                        tipo = 'persona';
                        seccionId = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Departamento'),
                      selected: tipo == 'departamento',
                      onSelected: (_) => setM(() {
                        tipo = 'departamento';
                        userId = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (tipo == 'persona')
                  SelectorBuscable<int>(
                    valor: userId,
                    hintTexto: 'Seleccionar persona…',
                    tituloHoja: 'Asignar a persona',
                    opciones: [for (final u in d.destinos.usuarios) (u.id, u.nombre)],
                    alElegir: (id) => setM(() => userId = id),
                  )
                else
                  SelectorBuscable<int>(
                    valor: seccionId,
                    hintTexto: 'Seleccionar departamento…',
                    tituloHoja: 'Asignar a departamento',
                    opciones: [
                      for (final s in d.destinos.secciones)
                        (s.id, '${s.nombre}${s.responsablesCount > 0 ? ' (${s.responsablesCount})' : ''}'),
                    ],
                    alElegir: (id) => setM(() => seccionId = id),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: notaCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Nota de asignación (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 6),
                  Text(err!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      if (tipo == 'persona' && (userId == null || userId! <= 0)) {
                        setM(() => err = 'Selecciona una persona.');
                        return;
                      }
                      if (tipo == 'departamento' && (seccionId == null || seccionId! <= 0)) {
                        setM(() => err = 'Selecciona un departamento.');
                        return;
                      }
                      Navigator.pop(ctx, true);
                    },
                    child: const Text('Guardar asignación'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final nota = notaCtrl.text.trim();
    notaCtrl.dispose();
    if (ok != true || !mounted) return;

    setState(() => _ocupadoId = it.id);
    try {
      final r = await _audApi.asignar(
        id: it.id,
        destinoTipo: tipo,
        asignadoUserId: tipo == 'persona' ? userId : null,
        asignadoSeccionId: tipo == 'departamento' ? seccionId : null,
        nota: nota,
      );
      if (!mounted) return;
      if (r.datos != null) _datos = r.datos;
      avisoCorto(context, r.msg);
    } catch (e) {
      if (mounted) avisoCorto(context, '$e');
    } finally {
      if (mounted) setState(() => _ocupadoId = null);
    }
  }

  Future<void> _reportarSolucion(AuditoriaPreviaItem it) async {
    final nota = await mostrarDialogoNotaAuditoria(
      context,
      titulo: 'Reportar solución (#${it.id})',
      etiquetaBoton: 'Enviar solución',
      hint: 'Describe cómo se corrigió o aclaró el caso…',
      obligatoria: true,
      colorBoton: const Color(0xFF0F766E),
    );
    if (nota == null || !mounted) return;
    setState(() => _ocupadoId = it.id);
    try {
      final r = await _audApi.reportarSolucion(id: it.id, nota: nota);
      if (!mounted) return;
      if (r.datos != null) _datos = r.datos;
      avisoCorto(context, r.msg);
    } catch (e) {
      if (mounted) avisoCorto(context, '$e');
    } finally {
      if (mounted) setState(() => _ocupadoId = null);
    }
  }

  Future<void> _comentar(AuditoriaPreviaItem it) async {
    final nota = await mostrarDialogoNotaAuditoria(
      context,
      titulo: 'Comentar en Auditoría #${it.id}',
      etiquetaBoton: 'Guardar comentario',
      hint: 'Escribe un comentario o seguimiento…',
      obligatoria: true,
    );
    if (nota == null || !mounted) return;
    setState(() => _ocupadoId = it.id);
    try {
      final r = await _audApi.comentar(id: it.id, nota: nota);
      if (!mounted) return;
      if (r.datos != null) _datos = r.datos;
      avisoCorto(context, r.msg);
    } catch (e) {
      if (mounted) avisoCorto(context, '$e');
    } finally {
      if (mounted) setState(() => _ocupadoId = null);
    }
  }

  Future<void> _aprobar(AuditoriaPreviaItem it) async {
    final nota = await mostrarDialogoNotaAuditoria(
      context,
      titulo: 'Aprobar y liberar (#${it.id})',
      etiquetaBoton: 'Aprobar y liberar',
      hint: 'Nota de aprobación de Presidencia (opcional)…',
      obligatoria: false,
      colorBoton: const Color(0xFF15803D),
    );
    if (nota == null || !mounted) return;
    setState(() => _ocupadoId = it.id);
    try {
      final r = await _audApi.aprobar(id: it.id, nota: nota);
      if (!mounted) return;
      if (r.datos != null) _datos = r.datos;
      avisoCorto(context, r.msg);
    } catch (e) {
      if (mounted) avisoCorto(context, '$e');
    } finally {
      if (mounted) setState(() => _ocupadoId = null);
    }
  }

  Future<void> _abrirAdjunto(AuditoriaPreviaAdjunto adj) async {
    if (adj.esImagen) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VisorImagenes(
            imagenes: [NetworkImage(adj.urlApi, headers: widget.api.cabeceras)],
            titulo: adj.nombre,
          ),
        ),
      );
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final limpio = adj.nombre.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final destino = File('${dir.path}/aud_${adj.auditoriaId}_$limpio');
      final f = await widget.api.descargar(adj.urlApi, destino);
      await OpenFilex.open(f.path);
    } catch (e) {
      if (mounted) avisoCorto(context, 'No se pudo abrir el adjunto: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando && _datos == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _datos == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 40, color: pal.gris),
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.texto)),
              const SizedBox(height: 12),
              FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }

    final d = _datos!;
    final items = _filtrados(d);
    final res = d.resumen;

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          // Buscador
          TextField(
            controller: _buscar,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 19),
              hintText: 'Buscar por #, título, motivo, chat o asignado…',
              suffixIcon: _buscar.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _buscar.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          // Filtros con contadores
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in [
                  ('pendientes', 'En auditoría (${res.pendientes})'),
                  ('para_mi', 'Para mí (${res.paraMi})'),
                  ('con_solucion', 'Con solución (${res.conSolucion})'),
                  ('aprobadas', 'Aprobadas (${res.aprobadas})'),
                  ('todas', 'Todas (${res.total})'),
                ]) ...[
                  ChoiceChip(
                    label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                    selected: _filtro == f.$1,
                    onSelected: (_) => setState(() => _filtro = f.$1),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.verified_user_outlined, size: 42, color: pal.gris),
                  const SizedBox(height: 8),
                  Text('No hay casos en este filtro.', style: TextStyle(color: pal.gris)),
                ],
              ),
            )
          else
            for (final it in items)
              _TarjetaAuditoriaPrevia(
                item: it,
                datos: d,
                api: widget.api,
                destacada: widget.auditoriaInicialId == it.id,
                ocupada: _ocupadoId == it.id,
                alAsignar: it.puedeAsignar ? () => _asignar(it, d) : null,
                alReportarSolucion: it.puedeReportarSolucion ? () => _reportarSolucion(it) : null,
                alComentar: () => _comentar(it),
                alAprobar: (d.puedeAprobar && it.enAuditoria) ? () => _aprobar(it) : null,
                alAbrirAdjunto: it.adjunto != null ? () => _abrirAdjunto(it.adjunto!) : null,
              ),
        ],
      ),
    );
  }
}

class _TarjetaAuditoriaPrevia extends StatelessWidget {
  const _TarjetaAuditoriaPrevia({
    required this.item,
    required this.datos,
    required this.api,
    required this.destacada,
    required this.ocupada,
    this.alAsignar,
    this.alReportarSolucion,
    required this.alComentar,
    this.alAprobar,
    this.alAbrirAdjunto,
  });

  final AuditoriaPreviaItem item;
  final AuditoriaPreviaDatos datos;
  final Api api;
  final bool destacada;
  final bool ocupada;
  final VoidCallback? alAsignar;
  final VoidCallback? alReportarSolucion;
  final VoidCallback alComentar;
  final VoidCallback? alAprobar;
  final VoidCallback? alAbrirAdjunto;

  @override
  Widget build(BuildContext context) {
    final enAud = item.enAuditoria;
    final colorEstado = enAud ? const Color(0xFFB91C1C) : const Color(0xFF15803D);
    final fondoEstado = enAud ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4);
    final asigTexto = item.asignadoUserId != null
        ? datos.nombreDe(item.asignadoUserId)
        : (item.asignadoSeccionNombre.isNotEmpty ? 'Depto: ${item.asignadoSeccionNombre}' : 'Sin asignar');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: destacada ? azulPrimario : (enAud ? const Color(0xFFFCA5A5) : pal.borde),
          width: destacada ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: fondoEstado, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    enAud ? 'En auditoría #${item.id}' : 'Aprobada #${item.id}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: colorEstado),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: pal.borde.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(item.tipoLabel, style: TextStyle(fontSize: 11, color: pal.texto)),
                ),
                const Spacer(),
                Text(
                  item.prioridad.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: item.prioridad == 'alta'
                        ? const Color(0xFFB91C1C)
                        : (item.prioridad == 'media' ? const Color(0xFFB45309) : azulPrimario),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.titulo.isNotEmpty ? item.titulo : item.tipoLabel,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.texto),
            ),
            const SizedBox(height: 3),
            Text(
              'Chat: ${item.conversacionNombre} · Enviado por ${datos.nombreDe(item.enviadoPor)}',
              style: TextStyle(fontSize: 11.5, color: pal.gris),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: fondoEstado.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Motivo: ${item.motivo}',
                style: TextStyle(fontSize: 12.5, color: pal.texto, height: 1.3),
              ),
            ),
            if (item.fichaCampos.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in item.fichaCampos.take(6))
                    Text('${c.key}: ${c.value}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ],
              ),
            ],
            if (item.adjunto != null) ...[
              const SizedBox(height: 8),
              if (item.adjunto!.esImagen)
                GestureDetector(
                  onTap: alAbrirAdjunto,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 130,
                      width: double.infinity,
                      child: FotoDeRed(
                        item.adjunto!.miniUrlApi,
                        cabeceras: api.cabeceras,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: alAbrirAdjunto,
                  icon: const Icon(Icons.attach_file, size: 16),
                  label: Text(item.adjunto!.nombre, overflow: TextOverflow.ellipsis),
                ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.assignment_ind_outlined, size: 15, color: pal.gris),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Asignado a: $asigTexto',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.texto),
                  ),
                ),
              ],
            ),
            if (item.tieneSolucion) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFCCFBF1).withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Solución (${datos.nombreDe(item.solucionadoPor)}): ${item.solucionNota}',
                  style: TextStyle(fontSize: 12, color: pal.texto),
                ),
              ),
            ],
            if (item.aprobada && item.aprobadaPor != null) ...[
              const SizedBox(height: 8),
              Text(
                'Aprobada por ${datos.nombreDe(item.aprobadaPor)}${item.notaAprobacion.isNotEmpty ? ': ${item.notaAprobacion}' : ''}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF15803D)),
              ),
            ],
            if (item.eventos.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: Text('Historial (${item.eventos.length})',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
                children: [
                  for (final ev in item.eventos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ${datos.nombreDe(ev.userId)} (${ev.accion}): ',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.texto)),
                          Expanded(
                            child: Text(ev.nota.isNotEmpty ? ev.nota : '—',
                                style: TextStyle(fontSize: 11.5, color: pal.gris)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            if (ocupada)
              const LinearProgressIndicator()
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (alAsignar != null)
                    OutlinedButton.icon(
                      onPressed: alAsignar,
                      icon: const Icon(Icons.person_add_alt_1, size: 15),
                      label: const Text('Asignar'),
                    ),
                  if (alReportarSolucion != null)
                    FilledButton.tonalIcon(
                      onPressed: alReportarSolucion,
                      icon: const Icon(Icons.build_circle_outlined, size: 15),
                      label: const Text('Reportar solución'),
                    ),
                  OutlinedButton.icon(
                    onPressed: alComentar,
                    icon: const Icon(Icons.comment_outlined, size: 15),
                    label: const Text('Comentar'),
                  ),
                  if (alAprobar != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                      onPressed: alAprobar,
                      icon: const Icon(Icons.verified_user_rounded, size: 15),
                      label: const Text('Aprobar y liberar'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
